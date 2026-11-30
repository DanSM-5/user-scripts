#!/usr/bin/env pwsh

# Re-encode a video to make it compatible with sites like whatsapp
# Output file is copied to clipboard and path is echo out for pipe use
#
# Usage:
#   towa.ps1 C:\path\to\video
#   'C:\path\to\video' | towa.ps1

[CmdletBinding()]
param(
  [Parameter(ValueFromRemainingArguments = $true, Position = 0)]
  [string[]]
  $File = $null,
  [Parameter(
    ValueFromPipeline = $true,
    ValueFromPipelineByPropertyName = $true
  )]
  [string[]]
  $PipeInput = @()
)

Begin {
  $pipePaths = New-Object System.Collections.Generic.List[string]
}

Process {
  foreach ($p in $PipeInput) {
    if ($p) { $pipePaths.Add($p) }
  }
}

End {
  # Positional arguments take precedence over pipeline input
  $filePath = ''
  if ($File -and ($File.Count -gt 0)) {
    $filePath = "$File"
  } elseif ($pipePaths.Count -gt 0) {
    $filePath = $pipePaths[0].TrimEnd("`r", "`n")
  }

  if (!$filePath) {
    exit
  }

  $tmp_file = ''

  try {
    $tmp_file = (New-TemporaryFile).FullName
  } catch {
    $tmp_file = ([System.IO.Path]::GetTempFilename())
  }

  # We just want the filename
  Remove-Item -Recurse -Force $tmp_file -ErrorAction SilentlyContinue
  $tmp_file = $tmp_file + '.mp4'

  $ffmpeg_args = @(
    '-i', "$filePath",
    '-c:v', 'libx264',
    '-crf', '23',
    '-c:a', 'aac',
    '-b:a', '128k',
    $tmp_file
  )

  ffmpeg @ffmpeg_args

  copy-file $tmp_file
  Write-Output $tmp_file
}
