import { handleSendEmail } from './handler.ts'

const key = 'fixture-service-credential'
const good = { to: 'recipient@example.test', subject: 'Maintenance', text: 'Test message.' }
const config = { serviceRoleKey: key, resendApiKey: 'fixture-provider-key', defaultFrom: 'sender@example.test' }

function equal(actual: unknown, expected: unknown) {
  if (actual !== expected) throw new Error(`Expected ${expected}, received ${actual}`)
}
function request(body: unknown, authorization: string | null = `Bearer ${key}`, contentType = 'application/json') {
  const headers = new Headers({ 'Content-Type': contentType })
  if (authorization !== null) headers.set('Authorization', authorization)
  return new Request('https://example.test/email', { method: 'POST', headers, body: JSON.stringify(body) })
}
const neverSend: typeof fetch = async () => { throw new Error('Unexpected provider call') }

Deno.test('anonymous, ordinary and incorrect credentials cannot send email', async () => {
  for (const token of [null, 'Bearer fixture-anon', 'Bearer fixture-user', 'Bearer wrong']) {
    let calls = 0
    const response = await handleSendEmail(request(good, token), {
      ...config, fetcher: async () => { calls++; return new Response('{}') },
    })
    equal(response.status, 403)
    equal(calls, 0)
  }
})

Deno.test('missing runtime credentials fail closed', async () => {
  for (const missing of ['serviceRoleKey', 'resendApiKey'] as const) {
    const result = await handleSendEmail(request(good), { ...config, [missing]: undefined, fetcher: neverSend })
    equal(result.status, 503)
  }
})

Deno.test('trusted backend can send one mock email with preserved contract', async () => {
  let calls = 0
  const response = await handleSendEmail(request({ ...good, html: '<p>Message</p>' }), {
    ...config, fetcher: async (url, options) => {
      calls++
      equal(url, 'https://api.resend.com/emails')
      equal(options?.method, 'POST')
      const data = JSON.parse(String(options?.body))
      equal(data.from, config.defaultFrom)
      equal(data.to[0], good.to)
      equal(data.subject, good.subject)
      equal(data.text, good.text)
      equal(data.html, '<p>Message</p>')
      return Response.json({ id: 'fixture-mail-id', extra: 'upstream data' })
    },
  })
  equal(calls, 1)
  equal(response.status, 200)
  equal((await response.json()).id, 'fixture-mail-id')
})

Deno.test('malformed, oversized and invalid requests cannot reach the provider', async () => {
  const input = [
    [request({ ...good, to: null }), 400],
    [request({ ...good, subject: 'bad\r\nheader' }), 400],
    [request({ ...good, to: Array(11).fill(good.to) }), 400],
    [request({ ...good, text: '', html: '' }), 400],
    [request({ ...good, from: 'bad\nheader@example.test' }), 400],
    [request({ ...good, text: 'a'.repeat(65537) }), 413],
    [request(good, `Bearer ${key}`, 'text/plain'), 415],
    [new Request('https://example.test/email', { method: 'POST', headers: {
      Authorization: `Bearer ${key}`, 'Content-Type': 'application/json',
    }, body: '{' }), 400],
    [new Request('https://example.test/email', { headers: { Authorization: `Bearer ${key}` } }), 405],
  ] as const
  for (const [req, expected] of input) {
    let calls = 0
    const response = await handleSendEmail(req, {
      ...config, fetcher: async () => { calls++; return new Response('{}') },
    })
    equal(response.status, expected)
    equal(calls, 0)
  }
})

Deno.test('provider errors are sanitized and rate limit metadata is preserved', async () => {
  const failed = await handleSendEmail(request(good), {
    ...config, fetcher: async () => Response.json({ secret: 'private upstream error' }, { status: 401 }),
  })
  equal(failed.status, 502)
  equal((await failed.json()).error, 'Email provider rejected the request.')
  const limited = await handleSendEmail(request(good), {
    ...config, fetcher: async () => new Response('private upstream data', {
      status: 429, headers: { 'Retry-After': '12' },
    }),
  })
  equal(limited.status, 429)
  equal(limited.headers.get('Retry-After'), '12')
  const transport = await handleSendEmail(request(good), { ...config, fetcher: neverSend })
  equal(transport.status, 502)
})
