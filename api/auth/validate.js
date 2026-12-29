import { createClient } from '@supabase/supabase-js'
import { resolveOwner } from '../_lib/owner.js'

export default async function handler(req, res) {
  // Only allow POST requests
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' })
  }

  // Use service key to bypass RLS
  const supabaseUrl = process.env.VITE_SUPABASE_URL
  const supabaseServiceKey = process.env.SUPABASE_SERVICE_KEY

  if (!supabaseUrl || !supabaseServiceKey) {
    console.error('Missing Supabase environment variables')
    return res.status(500).json({ error: 'Server configuration error' })
  }

  const supabase = createClient(supabaseUrl, supabaseServiceKey)

  try {
    const { team, status, error } = await resolveOwner(supabase, req.headers.authorization)

    if (status === 403) {
      return res.status(200).json({
        valid: false,
        message: 'Email not authorized for this league'
      })
    }

    if (error) {
      return res.status(status).json({ valid: false, message: error })
    }

    return res.status(200).json({
      valid: true,
      teamId: team.id,
      teamName: team.name,
      teamLogo: team.logo,
      isAdmin: team.approved_owners.is_admin || false
    })
  } catch (err) {
    console.error('Validation error:', err)
    return res.status(500).json({ error: 'Validation failed' })
  }
}
