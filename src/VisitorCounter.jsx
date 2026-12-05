import { useEffect, useState } from 'react'
import { pulseApi } from './api'

let visitRequest
function registerVisit() {
  if (!visitRequest) {
    try {
      let id = localStorage.getItem('mirea-visitor-id')
      if (!id) {
        id = crypto.randomUUID()
        localStorage.setItem('mirea-visitor-id', id)
      }
      visitRequest = pulseApi.visit(id)
    } catch {
      return Promise.reject(new Error('Visitor storage unavailable'))
    }
  }
  return visitRequest
}

export default function VisitorCounter() {
  const [count, setCount] = useState(null)
  useEffect(() => {
    let active = true
    registerVisit().then((data) => { if (active) setCount(data.visitors) }).catch(() => {})
    return () => { active = false }
  }, [])
  if (count === null) return null
  return <aside className="visitor-counter" title="Уникальные браузеры с момента запуска счётчика. После очистки данных браузера посетитель считается заново.">Посетители · {count.toLocaleString('ru-RU')}</aside>
}
