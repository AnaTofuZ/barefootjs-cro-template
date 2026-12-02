import { test, expect } from '@playwright/test'

if (process.env.CRO_TEST_CHROMIUM) {
  test.use({ launchOptions: { executablePath: process.env.CRO_TEST_CHROMIUM } })
}

test('Cro rendered counter hydrates and reacts to a click', async ({ page }) => {
  await page.goto('http://127.0.0.1:3100/')
  await expect(page.locator('p')).toHaveText('3')
  await page.getByRole('button', { name: '+1' }).click()
  await expect(page.locator('p')).toHaveText('4')
})
