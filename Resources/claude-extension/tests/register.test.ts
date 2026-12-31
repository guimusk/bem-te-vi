import { expect, mock, test } from 'claude-code/testing'

const context = { window: 200000 } as never
const week = { kind: 'seven_day', percentUsed: 63, resetsAt: '2027-01-05T11:00:00.000Z' }
const five = { kind: 'five_hour', percentUsed: 9.5, resetsAt: '2026-12-30T18:40:00.000Z' }

test('writes the windows, and only when there is something new', async ($, on) => {
  const files: [string, unknown][] = []
  mock.env(on, { HOME: '/Users/lia' })
  mock.clock(on, { now: 1000 })
  on('fs.write', (_, e) => {
    files.push([e.path, JSON.parse(e.text)])
    return { value: undefined }
  })
  on('session.measure', (_, e) => ({ changed: e.changed }))

  await $.session.measure({ context, rateLimits: [five, week], changed: ['rateLimits', 'cost'] })
  expect(files).toEqual([
    [
      '/Users/lia/Library/Application Support/Bem-te-vi/claude-limit.json',
      { version: 1, readAt: 1000, windows: [five, week] },
    ],
  ])
  // The five hours ended with nobody asking anything.
  await $.session.measure({ context, rateLimits: [week], changed: ['rateLimits'] })
  expect(files.length).toBe(1)
  // Another answer, with the same numbers: the time of the reading moves on.
  await $.session.measure({ context, rateLimits: [week], changed: ['cost'] })
  expect(files.length).toBe(2)
  // With an API key there are no windows.
  await $.session.measure({ context, rateLimits: [], changed: ['cost'] })
  expect(files.length).toBe(2)
})
