#!/usr/bin/env bash
set -euo pipefail

: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence output directory}"
time_cmd() { /usr/bin/time -p "$@"; }
time_cmd mkdir -p "$CAPTURE_DIR"
time_cmd node - "$CAPTURE_URL" "$CAPTURE_DIR" <<'NODE'
const fs = require('node:fs')
const path = require('node:path')
const { createRequire } = require('node:module')
const runtime = path.join(process.env.HOME, '.local/share/omgithub-playwright')
let chromium, config
try {
  const require = createRequire(path.join(runtime, 'package.json'))
  chromium = require('playwright').chromium
  config = JSON.parse(fs.readFileSync(path.join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'))
} catch (error) {
  console.error(`Browser setup is unavailable: ${error.message}`)
  process.exit(75)
}
if (process.platform === 'linux') {
  try { process.env.DISPLAY ||= ':' + fs.readFileSync(path.join(runtime, 'display'), 'utf8').trim() }
  catch (error) { console.error(`Browser display is unavailable: ${error.message}`); process.exit(75) }
}
const [url, output] = process.argv.slice(2)
try { new URL(url) } catch { console.error(`Invalid CAPTURE_URL: ${url}`); process.exit(1) }
const transient = error => Object.assign(error, { exitCode: 75 })
let browser
let exitCode = 0
;(async () => {
  try {
    browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }).catch(transient)
    const page = await browser.newPage({ viewport: { width: 1280, height: 900 }, deviceScaleFactor: 1 }).catch(transient)
    page.setDefaultTimeout(30000)
    const errors = []
    page.on('pageerror', error => errors.push(error.message))
    const origin = new URL(url).origin
    page.on('response', response => {
      if (response.status() >= 400 && new URL(response.url()).origin === origin) errors.push(`HTTP ${response.status()} ${response.url()}`)
    })
    let response
    try { response = await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45000 }) }
    catch (error) { throw transient(error) }
    if (!response?.ok()) {
      const status = response?.status()
      throw Object.assign(new Error(`Preview navigation returned HTTP ${status || 'no response'}`), { exitCode: !status || [408, 425, 429, 500, 502, 503, 504].includes(status) ? 75 : 1 })
    }
    try {
      await page.locator('#game').waitFor({ state: 'visible', timeout: 30000 })
      await page.waitForFunction(() => document.readyState !== 'loading' && !!document.querySelector('#scene') && document.querySelector('#scene').width > 0, { timeout: 30000 })
      await page.evaluate(() => document.fonts.ready)
    } catch (error) {
      throw Object.assign(new Error(`Game did not render: ${error.message}`), { exitCode: 1 })
    }
    await page.waitForTimeout(1200)
    await page.screenshot({ path: path.join(output, 'final-desktop.png'), fullPage: false, timeout: 30000 }).catch(error => { throw transient(error) })
    await page.setViewportSize({ width: 390, height: 844 })
    await page.waitForTimeout(500)
    await page.screenshot({ path: path.join(output, 'final-mobile.png'), fullPage: false, timeout: 30000 }).catch(error => { throw transient(error) })
    if (errors.length) throw Object.assign(new Error(`Rendering errors: ${errors.join('; ')}`), { exitCode: 1 })
    console.log(`Captured rendered desktop and mobile views from ${url} into ${output}`)
  } catch (error) {
    console.error(error)
    exitCode = error.exitCode || 1
  } finally {
    if (browser) {
      try { await browser.close() }
      catch (error) { console.error(`Could not close capture browser: ${error.message}`); exitCode ||= 75 }
    }
  }
})().then(() => process.exit(exitCode))
NODE
