import { preview } from 'astro'
import { chromium } from 'playwright'
import { afterAll, beforeAll, expect, test } from 'vitest'

let server: Awaited<ReturnType<typeof preview>>
beforeAll(async () => {
	server = await preview({ root: new URL('../../', import.meta.url).pathname, server: { host: '127.0.0.1', port: 0 }, logLevel: 'silent' })
}, 60_000)
afterAll(async () => { await server?.stop() })

type Tool = { name: string }
type WebMCPDocument = Document & {
	modelContext: { getTools(): Promise<Tool[]>; executeTool(tool: Tool, input: Record<string, never>): Promise<string> }
}

test.each([false, true])('production agent loading with native WebMCP enabled: %s', async enabled => {
	const browser = await chromium.launch({
		executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE_PATH,
		args: [enabled ? '--enable-experimental-web-platform-features' : '--disable-blink-features=WebMCP'],
	})
	try {
		const page = await browser.newPage({ permissions: ['clipboard-read', 'clipboard-write'] })
		for (const route of ['/', '/frameworks/']) {
			await page.goto(`http://127.0.0.1:${server.port}${route}`, { waitUntil: 'networkidle' })
			const scripts = await page.evaluate(() => performance.getEntriesByType('resource').map(entry => new URL(entry.name).pathname))
			expect(scripts.some(path => /\/webmcp\.[^/]+\.js$/.test(path))).toBe(enabled)
			expect(scripts.some(path => /\/install-agent\.[^/]+\.js$/.test(path))).toBe(false)

			let instructions: string | undefined
			if (route === '/frameworks/') {
				await page.locator('[data-framework="astro"]').click()
				await page.locator('[data-copy-agent-instructions]').click()
				await page.getByText('Copied!', { exact: true }).waitFor()
				instructions = await page.evaluate(() => navigator.clipboard.readText())
				expect(instructions).toContain('npx astro add @frontman-ai/astro')
			}
			if (enabled) {
				const result = await page.evaluate(async () => {
					const api = (document as WebMCPDocument).modelContext
					const tools = await api.getTools()
					return { count: tools.length, instructions: await api.executeTool(tools.find(tool => tool.name === 'how_to_install')!, {}) }
				})
				expect(result.count).toBe(6)
				if (instructions) expect(result.instructions).toBe(instructions)
				else expect(result.instructions).toContain('wp-admin')
			}
		}
	} finally {
		await browser.close()
	}
}, 30_000)
