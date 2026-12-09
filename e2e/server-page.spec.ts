import { test, expect } from '@playwright/test'

if (process.env.CRO_TEST_CHROMIUM) {
  test.use({ launchOptions: { executablePath: process.env.CRO_TEST_CHROMIUM } })
}

test('a client component under a server component hydrates as its own root', async ({ page }) => {
  const response = await page.goto('http://127.0.0.1:3101/page')
  const source = await response!.text()
  expect(source.match(/<main\b[^>]*>/)![0]).not.toContain('bf-p=')
  expect(source).not.toContain('server-only-test-value')
  await expect(page.locator('main p')).toHaveText('7')
  await page.getByRole('button', { name: '+1' }).click()
  await expect(page.locator('main p')).toHaveText('8')
})
