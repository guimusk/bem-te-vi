import type { Register } from 'claude-code'

/**
 * Writes what Claude Code already knows about the plan's limit in a file the Bem-te-vi app reads: which window, how
 * much of it is used and when it renews. It looks at nothing else, and sends nothing anywhere.
 */
export const register: Register = on => {
  let before = new Map<string, string>()

  on('session.measure', async ($, e, next) => {
    const now = new Map(e.rateLimits.map(limit => [limit.kind, `${limit.percentUsed} ${limit.resetsAt}`]))
    // The cost only grows when an answer arrives. Without one, a window that expired here would erase what another
    // session has just written.
    const isNew = e.changed.includes('cost') || [...now].some(([kind, value]) => before.get(kind) !== value)
    before = now
    const home = await $.env.get('HOME')
    if (isNew && now.size > 0 && home) {
      const windows = e.rateLimits.map(({ kind, percentUsed, resetsAt }) => ({ kind, percentUsed, resetsAt }))
      await $.fs.write(
        `${home}/Library/Application Support/Bem-te-vi/claude-limit.json`,
        JSON.stringify({ version: 1, readAt: await $.clock.now(), windows }),
      )
    }
    return next(e)
  }).catch(($, e, next) => next(e))
}
