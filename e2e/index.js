// @ts-check
/**
 * Shared Playwright pieces for testing live WordPress sites. See the README's "Browser tests (e2e)" section.
 */
module.exports = {
  ...require('./config'),
  ...require('./fixtures'),
  ...require('./helpers'),
  ...require('./suites')
}
