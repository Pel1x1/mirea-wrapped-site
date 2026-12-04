const API_URL = (import.meta.env.VITE_API_URL || 'https://ch.pixel-cloud.site:9443/api').replace(/\/$/, '')

async function request(path, body) {
  const response = await fetch(`${API_URL}${path}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  })
  let payload = {}
  try { payload = await response.json() } catch { throw new Error('Сервер вернул непонятный ответ. Попробуй ещё раз.') }
  if (!response.ok) throw new Error(payload.error || 'Что-то пошло не так')
  return payload
}

export const pulseApi = {
  start: (credentials) => request('/auth/start', credentials),
  code: (flowId, code) => request('/auth/code', { flowId, code }),
  wrapped: (authToken, settings) => request('/wrapped', { authToken, ...settings }),
  logout: (token) => request('/logout', { token }).catch(() => null),
}
