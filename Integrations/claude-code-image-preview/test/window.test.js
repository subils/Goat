import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdtempSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { writeFileSync } from 'node:fs'
import { MACOS, WINDOWS } from '../hooks/window.ts'

test('Windows creates a per-monitor popup and fits the picture at the pointer’s scale', { skip: process.platform !== 'win32' }, t => {
  const temp = mkdtempSync(join(tmpdir(), 'image-preview-'))
  t.after(() => rmSync(temp, { recursive: true, force: true }))

  // Build the real form without showing it. Check its native DPI mode, then exercise the
  // layout with synthetic monitors so the runner only needs a single display.
  const script = WINDOWS.replace('try { $image =', `
$sample = New-Object System.Drawing.Bitmap(2400, 1200)
$sample.Save($env:IMAGE_PREVIEW_FILE, [System.Drawing.Imaging.ImageFormat]::Png)
$sample.Dispose()
try { $image =`).replace('[System.Windows.Forms.Application]::Run($form)', `
Add-Type -TypeDefinition @'
public static class WindowDpi {
  [System.Runtime.InteropServices.DllImport("user32.dll")]
  public static extern System.IntPtr GetWindowDpiAwarenessContext(System.IntPtr window);
  [System.Runtime.InteropServices.DllImport("user32.dll")]
  public static extern int GetAwarenessFromDpiAwarenessContext(System.IntPtr context);
}
'@
$context = [WindowDpi]::GetWindowDpiAwarenessContext($form.Handle)
if ([WindowDpi]::GetAwarenessFromDpiAwarenessContext($context) -ne 2) { throw 'Not per-monitor aware' }

$popup = [pscustomobject]@{ Bounds = $null; Padding = $null }
$right = [System.Drawing.Rectangle]::new(2560, 0, 3840, 2160)
Set-PreviewBounds $popup $image ([System.Drawing.Point]::new(3000, 1200)) $right 2.0 320
if ($popup.Bounds -ne [System.Drawing.Rectangle]::new(2668, 836, 664, 344)) { throw "200%: $($popup.Bounds)" }

$left = [System.Drawing.Rectangle]::new(-2560, 0, 2560, 1440)
$small = @{ Width = 400; Height = 200 }
Set-PreviewBounds $popup $small ([System.Drawing.Point]::new(-10, 10)) $left 1.5 320
if ($popup.Bounds -ne [System.Drawing.Rectangle]::new(-418, 25, 418, 218)) { throw "150%: $($popup.Bounds)" }
$form.Dispose()
$image.Dispose()
Write-Output 'ok'
`)
  const encoded = Buffer.from(script, 'utf16le').toString('base64')
  const result = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-EncodedCommand', encoded], {
    env: { ...process.env, TEMP: temp, IMAGE_PREVIEW_FILE: join(temp, 'sample.png') },
    encoding: 'utf8',
    timeout: 30000
  })
  assert.ifError(result.error)
  assert.equal(result.status, 0, result.stderr || result.stdout)
  assert.equal(result.stdout.trim(), 'ok')
})

/** A blank 24-bit BMP, which NSImage reads. */
function bmp (path, width, height) {
  const row = Math.ceil((width * 3) / 4) * 4
  const data = Buffer.alloc(54 + row * height)
  data.fill(0x80, 54)
  data.write('BM', 0)
  data.writeUInt32LE(data.length, 2)
  data.writeUInt32LE(54, 10)
  data.writeUInt32LE(40, 14)
  data.writeInt32LE(width, 18)
  data.writeInt32LE(height, 22)
  data.writeUInt16LE(1, 26)
  data.writeUInt16LE(24, 28)
  data.writeUInt32LE(0, 30)
  data.writeUInt32LE(row * height, 34)
  writeFileSync(path, data)
}

test('macOS sizes the panel small and centres it just above the pointer, or under it', { skip: process.platform !== 'darwin' }, t => {
  const temp = mkdtempSync(join(tmpdir(), 'image-preview-'))
  t.after(() => rmSync(temp, { recursive: true, force: true }))
  bmp(join(temp, 'wide.bmp'), 1280, 640)
  bmp(join(temp, 'tall.bmp'), 400, 1200)
  bmp(join(temp, 'small.bmp'), 200, 100)

  // The real script up to the panel: the pointer, the screen's visible area and its scale made up,
  // and the frame printed instead of a window shown.
  const replace = (script, from, to) => {
    assert.ok(script.includes(from), from)
    return script.replaceAll(from, to)
  }
  let script = replace(MACOS, 'const mouse = $.NSEvent.mouseLocation', "const mouse = JSON.parse(read('TEST_POINTER'))")
  script = replace(script, 'const area = screen.visibleFrame', "const area = JSON.parse(read('TEST_AREA'))")
  script = replace(script, 'screen.backingScaleFactor', '2')
  script = replace(script, '  // Borderless and non-activating', '  say(JSON.stringify({ x, y, width: outer.width, height: outer.height })); return\n  // Borderless and non-activating')

  const frame = (image, pointer, area = [0, 0, 1440, 875]) => {
    const result = spawnSync('osascript', ['-l', 'JavaScript', '-e', script], {
      env: {
        ...process.env,
        IMAGE_PREVIEW_FILE: join(temp, image),
        TEST_POINTER: JSON.stringify({ x: pointer[0], y: pointer[1] }),
        TEST_AREA: JSON.stringify({ origin: { x: area[0], y: area[1] }, size: { width: area[2], height: area[3] } })
      },
      encoding: 'utf8',
      timeout: 30000
    })
    assert.ifError(result.error)
    assert.equal(result.status, 0, result.stderr)
    return JSON.parse(result.stdout.trim())
  }

  // 640 × 320 points shrunk to 320 on its longest side, 6 points of padding around: centred on the
  // pointer, its bottom edge 10 points above it (AppKit counts y upwards).
  assert.deepEqual(frame('wide.bmp', [700, 400]), { x: 534, y: 410, width: 332, height: 172 })
  // No room above: under the pointer, still centred.
  assert.deepEqual(frame('wide.bmp', [700, 800]), { x: 534, y: 618, width: 332, height: 172 })
  // Kept on the screen at its left and right edges.
  assert.deepEqual(frame('wide.bmp', [20, 400]), { x: 0, y: 410, width: 332, height: 172 })
  assert.deepEqual(frame('wide.bmp', [1430, 400]), { x: 1108, y: 410, width: 332, height: 172 })
  // A screen left of the main one, the pointer at its top right corner.
  assert.deepEqual(frame('wide.bmp', [-10, 1075], [-1920, 0, 1920, 1080]), { x: -332, y: 893, width: 332, height: 172 })
  // Never taller than 40% of the screen: 600 points high, 240 at most.
  assert.deepEqual(frame('tall.bmp', [700, 200], [0, 0, 1440, 600]), { x: 654, y: 210, width: 92, height: 252 })
  // A small picture is never enlarged.
  assert.deepEqual(frame('small.bmp', [700, 400]), { x: 644, y: 410, width: 112, height: 62 })
})
