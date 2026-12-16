#!/usr/bin/env pwsh

# Resolve the real destination of tracking/redirect urls from
# search engines (google, bing, brave, ...) without a browser.
#
# Usage:
#   unwrap-url 'https://www.bing.com/ck/a?...' ['https://...' ...]
#   clip-paste | unwrap-url
#
# Urls can be given as arguments or from the pipeline (one or more per line).
# Prints one resolved url per input url.
#
# Brave: `https://search.brave.com/go/v1#<token>` keeps the token in the
# fragment, which is never sent to the server, so the token is requested
# as a path instead and the destination is read from the returned page.
# Others: the url of the http redirect (3xx Location) is printed.
#
# Dependencies: none. Uses the curl executable when available
# (curl.exe ships with Windows 10+), otherwise .NET HttpClient.

$UserAgent = 'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0'

# Real curl binary only, not the `curl` alias of Invoke-WebRequest
$Curl = Get-Command -Name 'curl' -CommandType Application -ErrorAction SilentlyContinue |
  Select-Object -First 1 -ExpandProperty Source

$Client = $null
$NullDevice = if ($IsWindows -or ($env:OS -eq 'Windows_NT')) { 'NUL' } else { '/dev/null' }

function Get-HttpClient {
  if (-not $script:Client) {
    # Windows PowerShell 5.1 pins old TLS versions by default and some
    # servers (e.g. brave) drop the connection. Let the OS negotiate it.
    try {
      [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::SystemDefault
    } catch {
      [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    }
    Add-Type -AssemblyName System.Net.Http
    $handler = New-Object System.Net.Http.HttpClientHandler
    $handler.AllowAutoRedirect = $false
    $script:Client = New-Object System.Net.Http.HttpClient($handler)
    $script:Client.DefaultRequestHeaders.Add('User-Agent', $UserAgent)
  }
  return $script:Client
}

function Get-RedirectUrl([string] $Url) {
  if ($Curl) {
    return (& $Curl -s -o $NullDevice -A $UserAgent -w '%{redirect_url}' $Url) -join ''
  }

  $response = (Get-HttpClient).GetAsync($Url).GetAwaiter().GetResult()
  try {
    $location = $response.Headers.Location
    if (-not $location) { return '' }
    # Location may be relative to the requested url
    return ([Uri]::new([Uri]$Url, $location)).AbsoluteUri
  } finally {
    $response.Dispose()
  }
}

function Get-PageContent([string] $Url) {
  if ($Curl) {
    return (& $Curl -fsSL -A $UserAgent $Url) -join "`n"
  }

  $client = Get-HttpClient
  # Follow redirects manually as the shared client does not
  for ($i = 0; $i -lt 5; $i++) {
    $response = $client.GetAsync($Url).GetAwaiter().GetResult()
    try {
      if ($response.Headers.Location) {
        $Url = ([Uri]::new([Uri]$Url, $response.Headers.Location)).AbsoluteUri
        continue
      }
      if (-not $response.IsSuccessStatusCode) { return '' }
      return $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    } finally {
      $response.Dispose()
    }
  }
  return ''
}

function Get-BraveUrl([string] $Token) {
  $html = Get-PageContent "https://search.brave.com/go/v1/$Token"
  if ($html -match 'class="destination[^"]*" href="([^"]*)"') {
    return [System.Net.WebUtility]::HtmlDecode($Matches[1])
  }
  return ''
}

function Resolve-Url([string] $Url) {
  $result = ''
  try {
    if ($Url -match '/go/v1[#/]([A-Za-z0-9_-]{40,})') {
      $result = Get-BraveUrl $Matches[1]
    } else {
      $result = Get-RedirectUrl $Url
    }
  } catch {
    Write-Debug $_
  }

  if (-not $result) {
    [Console]::Error.WriteLine("unwrap-url: could not resolve: $Url")
    $script:ExitStatus = 1
    return
  }

  Write-Output $result
}

$ExitStatus = 0

# Arguments first, otherwise pipeline input
$inputUrls = if ($args.Count -gt 0) { $args } else { @($input) }

if ($inputUrls.Count -eq 0) {
  [Console]::Error.WriteLine("Usage: unwrap-url <url>...`n       <command> | unwrap-url")
  exit 1
}

foreach ($line in $inputUrls) {
  # Allow several urls in the same line
  foreach ($url in ("$line" -split '\s+')) {
    if ($url) { Resolve-Url $url }
  }
}

if ($Client) { $Client.Dispose() }

exit $ExitStatus
