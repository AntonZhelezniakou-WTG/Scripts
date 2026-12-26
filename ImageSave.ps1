# Get image from clipboard (Get-Clipboard handles STA/MTA threading internally)
$image = Get-Clipboard -Format Image
if ($null -eq $image) {
	Write-Error 'No image in clipboard.'
	return
}

# Build a unique path in the temp folder
$fileName = 'clipboard_{0:yyyyMMdd_HHmmss}_{1}.png' -f (Get-Date), [guid]::NewGuid().ToString('N').Substring(0, 8)
$filePath = Join-Path $env:TEMP $fileName

# Save as PNG (lossless, preserves transparency)
$image.Save($filePath, [System.Drawing.Imaging.ImageFormat]::Png)
$image.Dispose()

# Replace clipboard content with the absolute path to the saved file
Set-Clipboard -Value $filePath
Write-Host "Saved to: $filePath"