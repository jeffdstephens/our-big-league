/**
 * Resolve the approved owner behind a request's bearer token.
 * The email comes from the verified token, never from the request body.
 * @param {import('@supabase/supabase-js').SupabaseClient} supabase - Service-role client
 * @param {string|undefined} authHeader - Authorization header
 * @returns {Promise<{team: Object|null, status: number, error: string|null}>}
 */
export async function resolveOwner(supabase, authHeader) {
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return { team: null, status: 401, error: 'Authorization required' }
  }

  const token = authHeader.slice('Bearer '.length)
  const { data: { user }, error: authError } = await supabase.auth.getUser(token)

  if (authError || !user) {
    return { team: null, status: 401, error: 'Invalid or expired token' }
  }

  if (!user.email || !user.email_confirmed_at) {
    return { team: null, status: 403, error: 'Email address is not confirmed' }
  }

  const { data: team, error: teamError } = await supabase
    .from('teams')
    .select('id, name, logo, team_contacts!inner(email), approved_owners!inner(id, is_admin)')
    .eq('team_contacts.email', user.email.toLowerCase())
    .maybeSingle()

  if (teamError) {
    console.error('Owner lookup error:', teamError)
    return { team: null, status: 500, error: 'Owner lookup failed' }
  }

  if (!team) {
    return { team: null, status: 403, error: 'User is not an approved league owner' }
  }

  return { team, status: 200, error: null }
}
