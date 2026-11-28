import { preview } from 'astro'
import { readFile } from 'node:fs/promises'
import { chromium } from 'playwright'
import { expect, test } from 'vitest'

test('production pages run their scripts under CSP without allowing arbitrary inline scripts', async () => {
	const headers = await readFile('dist/_headers', 'utf8')
	const policy = headers.match(/^  Content-Security-Policy: (.+)$/m)![1]
	const script = policy.split(';').find(value => value.trimStart().startsWith('script-src '))!
	expect(script).not.toContain("'unsafe-inline'")
	expect(script).toContain('https://static.cloudflareinsights.com/beacon.min.js/')
	expect(policy).toContain('https://cloudflareinsights.com/cdn-cgi/rum')
	expect(headers).toContain('Cross-Origin-Opener-Policy: same-origin')
	expect(headers).toContain("Content-Security-Policy-Report-Only: require-trusted-types-for 'script'")

	const server = await preview({ server: { host: '127.0.0.1', port: 0 }, logLevel: 'silent' })
	try {
		const browser = await chromium.launch({ executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE_PATH })
		try {
			const page = await browser.newPage()
			const violations: string[] = []
			page.on('console', message => {
				if (message.type() === 'error' && /content security policy/i.test(message.text())) violations.push(message.text())
			})
			for (const path of ['/', '/docs/installation/', '/frameworks/', '/blog/getting-started/', '/pricing/']) {
				await page.goto(`http://127.0.0.1:${server.port}${path}`)
				const meta = await page.locator('head > :first-child').getAttribute('content')
				expect(meta).toMatch(/^script-src /)
				expect(meta).not.toContain("'unsafe-inline'")
				for (const hash of meta!.match(/'sha256-[^']+'/g) ?? []) expect(script).toContain(hash)
				await page.locator('#astro-consent-banner').waitFor()
				expect(await page.evaluate(() => typeof (window as any).trackEvent)).toBe('function')
				expect(violations, path).toEqual([])
			}
			await page.evaluate(() => {
				const unlisted = document.createElement('script')
				unlisted.textContent = 'document.title = "unlisted inline script ran"'
				document.head.append(unlisted)
			})
			expect(await page.title()).not.toBe('unlisted inline script ran')
			await expect.poll(() => violations.length).toBeGreaterThan(0)
		} finally {
			await browser.close()
		}
	} finally {
		await server.stop()
	}
}, 60_000)
