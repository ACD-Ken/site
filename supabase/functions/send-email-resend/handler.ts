import { timingSafeEqual } from 'node:crypto'

const MAX_BODY_BYTES = 64 * 1024
const MAX_RECIPIENTS = 10
const MAX_SUBJECT_LENGTH = 250
const encoder = new TextEncoder()

type EmailFetcher = (url: string, init: {
  method: 'POST'
  headers: Record<string, string>
  body: string
  signal: AbortSignal
}) => Promise<Response>

interface EmailConfig {
  serviceRoleKey?: string
  resendApiKey?: string
  defaultFrom: string
  fetcher?: EmailFetcher
}

function json(status: number, body: unknown, headers: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...headers },
  })
}

function isServerAuthorized(request: Request, key: string) {
  const presented = request.headers.get('Authorization')?.match(/^Bearer ([^\s]+)$/i)?.[1]
  if (!presented) return false
  const expectedBytes = encoder.encode(key)
  const presentedBytes = encoder.encode(presented)
  return expectedBytes.length === presentedBytes.length &&
    timingSafeEqual(expectedBytes, presentedBytes)
}

async function readBoundedJson(request: Request) {
  const length = request.headers.get('Content-Length')
  if (length && Number(length) > MAX_BODY_BYTES) return { ok: false, status: 413 } as const
  if (!request.body) return { ok: false, status: 400 } as const

  const reader = request.body.getReader()
  const chunks: Uint8Array[] = []
  let total = 0
  try {
    while (true) {
      const { done, value } = await reader.read()
      if (done) break
      total += value.byteLength
      if (total > MAX_BODY_BYTES) {
        await reader.cancel().catch(() => undefined)
        return { ok: false, status: 413 } as const
      }
      chunks.push(value)
    }
    const bytes = new Uint8Array(total)
    let offset = 0
    for (const chunk of chunks) {
      bytes.set(chunk, offset)
      offset += chunk.byteLength
    }
    const value: unknown = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes))
    return { ok: true, value } as const
  } catch {
    return { ok: false, status: 400 } as const
  } finally {
    reader.releaseLock()
  }
}

function isEmail(value: unknown): value is string {
  return typeof value === 'string' && value.length <= 254 &&
    /^[^\s@<>,]+@[^\s@<>,]+\.[^\s@<>,]+$/.test(value)
}

function isSender(value: unknown): value is string {
  if (typeof value !== 'string' || value.length > 320 || /[\r\n]/.test(value)) return false
  const address = value.match(/^[^<>]+ <([^<>]+)>$/)?.[1] ?? value
  return isEmail(address)
}

function emailPayload(value: unknown, defaultFrom: string) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null
  const { to, subject, text, html, from = defaultFrom } = value as Record<string, unknown>
  const recipients = Array.isArray(to) ? to : [to]
  if (recipients.length < 1 || recipients.length > MAX_RECIPIENTS || !recipients.every(isEmail)) return null
  if (typeof subject !== 'string' || !subject.trim() || subject.length > MAX_SUBJECT_LENGTH || /[\r\n]/.test(subject)) return null
  if (!isSender(from)) return null
  if ((text !== undefined && typeof text !== 'string') || (html !== undefined && typeof html !== 'string')) return null
  if (!(typeof text === 'string' && text.trim()) && !(typeof html === 'string' && html.trim())) return null
  return {
    from,
    to: recipients,
    subject,
    ...(text ? { text } : {}),
    ...(html ? { html } : {}),
  }
}

export async function handleSendEmail(request: Request, config: EmailConfig) {
  // A gateway-verified anon or user JWT is not permission to send mail.
  if (!config.serviceRoleKey) return json(503, { error: 'Email service unavailable.' })
  if (!isServerAuthorized(request, config.serviceRoleKey)) return json(403, { error: 'Forbidden.' })
  if (request.method !== 'POST') return json(405, { error: 'Method not allowed.' }, { Allow: 'POST' })
  if (!config.resendApiKey) return json(503, { error: 'Email service unavailable.' })
  if (!/^application\/json(?:\s*;|$)/i.test(request.headers.get('Content-Type') ?? '') ||
      !/^(?:identity)?$/i.test(request.headers.get('Content-Encoding') ?? '')) {
    return json(415, { error: 'Send uncompressed application/json.' })
  }

  const parsed = await readBoundedJson(request)
  if (!parsed.ok) return json(parsed.status, { error: parsed.status === 413 ? 'Request too large.' : 'Invalid JSON body.' })
  const payload = emailPayload(parsed.value, config.defaultFrom)
  if (!payload) return json(400, { error: 'Invalid email payload.' })

  try {
    const upstream = await (config.fetcher ?? fetch)('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${config.resendApiKey}`,
      },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(15000),
    })
    if (!upstream.ok) {
      await upstream.body?.cancel().catch(() => undefined)
      const retryAfter = upstream.headers.get('Retry-After')
      if (upstream.status === 429) {
        return json(429, { error: 'Email service rate limit reached.' },
          retryAfter && /^\d{1,5}$/.test(retryAfter) ? { 'Retry-After': retryAfter } : {})
      }
      return json(502, { error: 'Email provider rejected the request.' })
    }
    const result = await upstream.json().catch(() => null)
    // Do not expose arbitrary upstream response data, even to authorized callers.
    const id = typeof result?.id === 'string' && result.id.length <= 128 ? result.id : undefined
    return json(upstream.status, id ? { id } : { success: true })
  } catch {
    return json(502, { error: 'Email provider unavailable.' })
  }
}
