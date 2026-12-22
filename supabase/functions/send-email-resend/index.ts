import { handleSendEmail } from './handler.ts'

const defaultFrom = "onboarding@resend.dev"

Deno.serve((request) => handleSendEmail(request, {
  serviceRoleKey: Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
  resendApiKey: Deno.env.get('RESEND_API_KEY'),
  defaultFrom,
}))
