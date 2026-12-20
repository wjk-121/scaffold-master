import type { CurrentUser, LoginResponse } from './auth'

const TOKEN_KEY = 'scaffold.token'
const USER_KEY = 'scaffold.user'
const EXPIRES_KEY = 'scaffold.expiresAt'

export interface AuthSessionOptions {
  localStorage?: Storage
  sessionStorage?: Storage
}

export interface StoredUser {
  id?: number
  username: string
  nickname: string
  deptName?: string
  roles?: string[]
  permissions?: string[]
}

export function createAuthSession(options: AuthSessionOptions = {}) {
  const local = options.localStorage ?? safeStorage('localStorage')
  const session = options.sessionStorage ?? safeStorage('sessionStorage')

  // 清掉旧版长期保存的登录态。新版只在用户同意后记住账号文本。
  ;[TOKEN_KEY, USER_KEY, EXPIRES_KEY].forEach(key => local.removeItem(key))
  const accountKey = 'scaffold.account'
  function rememberAccount(value: string) {
    try {
      if (value) local.setItem(accountKey, value)
      else local.removeItem(accountKey)
    } catch { /* 禁用持久存储时不影响本次登录 */ }
  }

  function save(login: LoginResponse, user: StoredUser | CurrentUser) {
    clear()
    const storage = session
    storage.setItem(TOKEN_KEY, login.token)
    storage.setItem(USER_KEY, JSON.stringify(user))
    storage.setItem(EXPIRES_KEY, String(Date.now() + login.expiresIn * 1000))
  }

  function token() {
    const storage = session
    const expiresAt = Number(storage.getItem(EXPIRES_KEY) || 0)
    if (expiresAt && expiresAt < Date.now()) {
      clear()
      return null
    }
    return storage.getItem(TOKEN_KEY)
  }

  function user(): StoredUser | null {
    const raw = session.getItem(USER_KEY)
    return raw ? JSON.parse(raw) as StoredUser : null
  }

  function expiresAt() {
    return Number(session.getItem(EXPIRES_KEY) || 0)
  }

  function isAuthenticated() {
    return Boolean(token())
  }

  function clear() {
    ;[local, session].forEach(storage => {
      storage.removeItem(TOKEN_KEY)
      storage.removeItem(USER_KEY)
      storage.removeItem(EXPIRES_KEY)
    })
  }

  return { save, token, user, isAuthenticated, rememberAccount, account: () => local.getItem(accountKey) || '', expiresAt, clear }
}

function safeStorage(name: 'localStorage' | 'sessionStorage'): Storage {
  try { if (typeof window !== 'undefined' && window[name]) return window[name] } catch { /* 隐私模式下退回内存 */ }
  const data = new Map<string, string>()
  return {
    get length() { return data.size },
    clear: () => data.clear(),
    getItem: (key: string) => data.get(key) ?? null,
    key: (index: number) => Array.from(data.keys())[index] ?? null,
    removeItem: (key: string) => data.delete(key),
    setItem: (key: string, value: string) => data.set(key, value),
  }
}

export const authSession = createAuthSession()
