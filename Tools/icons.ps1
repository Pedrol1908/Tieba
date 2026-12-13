# Compile Android launcher resources into Xcode icon sets and in-app previews.
# Run with PowerShell in STA mode on Windows when the upstream assets change.
using namespace System.Windows
using namespace System.Windows.Media
using namespace System.Windows.Media.Imaging
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore
$root = (Resolve-Path -LiteralPath "$PSScriptRoot/..").Path
$assets = Join-Path $root 'iOS/Assets.xcassets'
$android = Join-Path $root 'app/src/main/res'
[xml]$values = Get-Content -LiteralPath "$android/values/colors.xml" -Raw -Encoding UTF8
function Get-LauncherBrush([string]$color) {
    if ($color.StartsWith('@color/')) {
        $name = $color.Substring(7)
        $color = ($values.resources.color | Where-Object { $_.name -eq $name }).InnerText
    }
    return [SolidColorBrush]::new([ColorConverter]::ConvertFromString($color))
}
function Export-LauncherResource([string]$name,[string]$source,[int]$width) {
    $visual = [DrawingVisual]::new()
    $context = $visual.RenderOpen()
    $rect = [Rect]::new(0,0,$width,$width)
    if ($name -eq 'AppIcon') {
        $image = [BitmapImage]::new([Uri]::new("$assets/AppIcon.appiconset/AppIcon.png"))
        $context.DrawImage($image,$rect)
    } else {
        $fill = Get-LauncherBrush "@color/$($source)_background"
        $context.DrawRectangle($fill,$null,$rect)
        if ($name -eq 'Classic') {
            $bitmap = [BitmapImage]::new([Uri]::new("$android/mipmap-xxxhdpi/ic_launcher_foreground.png"))
            $context.DrawImage($bitmap,[Rect]::new(-0.45*$width,-0.45*$width,1.9*$width,1.9*$width))
        } else {
            [xml]$vector = Get-Content -LiteralPath "$android/drawable/$($source)_foreground.xml" -Raw -Encoding UTF8
            # Use the adaptive icon's central viewport. The OS applies the outer mask.
            $scale = $width / 70.0
            $context.PushTransform([MatrixTransform]::new($scale,0,0,$scale,-15*$scale,-15*$scale))
            foreach ($entry in $vector.vector.group.path) {
                $brush = Get-LauncherBrush $entry.GetAttribute('android:fillColor')
                $geometry = [Geometry]::Parse($entry.GetAttribute('android:pathData'))
                $context.DrawGeometry($brush,$null,$geometry)
            }
            $context.Pop()
        }
    }
    $context.Close()
    $output = [RenderTargetBitmap]::new($width,$width,96,96,[PixelFormats]::Pbgra32)
    $output.Render($visual)
    $rgb = [FormatConvertedBitmap]::new($output,[PixelFormats]::Bgr24,$null,0)
    $encoder = [PngBitmapEncoder]::new()
    $encoder.Frames.Add([BitmapFrame]::Create($rgb))
    if ($width -eq 1024) {
        $folder = "$assets/$name.appiconset"
        $slot = @{idiom='universal';filename="$name.png";platform='ios';size='1024x1024'}
    } else {
        $name = $name + 'Preview'
        $folder = "$assets/$name.imageset"
        $slot = @{idiom='universal';filename="$name.png";scale='3x'}
    }
    [void][IO.Directory]::CreateDirectory($folder)
    $stream = [IO.File]::Create("$folder/$name.png")
    try { $encoder.Save($stream) } finally { $stream.Dispose() }
    $catalog = [ordered]@{images=@($slot);info=@{version=1;author='xcode'}}
    $catalog | ConvertTo-Json -Depth 4 -Compress | Set-Content -Encoding utf8NoBOM -LiteralPath "$folder/Contents.json"
}
Export-LauncherResource 'AppIcon' '' 192
foreach ($width in 1024,192) {
    Export-LauncherResource 'Themed' 'ic_launcher_new_themed' $width
    Export-LauncherResource 'Inverted' 'ic_launcher_new_invert' $width
    Export-LauncherResource 'Classic' 'ic_launcher' $width
}
