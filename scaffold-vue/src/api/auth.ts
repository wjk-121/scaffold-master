import type { HttpClient } from './http'

export interface LoginRequest {
  username: string
  password: string
  captcha: string
  captchaUuid: string
}

export interface CaptchaResponse {
  uuid: string
  image: string
}

/** ready 表示已设置，local 表示允许在主机操作，bark 表示服务端已启用推送通道。 */
export interface SetupState { ready: boolean; local: boolean; bark: boolean }
export interface SetupRequest { name: string; phone: string; password: string; confirmation: string }
export interface CodeRequest { username: string; code: string }
export interface BarkSettings { enabled: boolean; local: boolean; mask: string }
export interface BarkChange { password: string; key: string; action: 'save' | 'test' | 'remove' }

export interface LoginResponse {
  factorTicket?: string // 有此字段时只完成第一步，不能写入登录态
  token: string
  expiresIn: number
}

export interface ChangePasswordRequest {
  oldPassword: string
  newPassword: string
}

export interface CurrentUser {
  userId?: number // /auth/me 的账号编号，id 保留兼容旧数据
  id?: number
  username: string
  nickname: string
  deptId?: number
  deptName?: string
  roles: string[]
  permissions: string[]
}

export interface RouteItem {
  id?: number
  parentId?: number
  name: string
  routeName?: string
  routePath?: string
  path?: string
  component?: string
  icon?: string
  permission?: string
  children?: RouteItem[]
}

export interface RoutesResponse {
  routes: RouteItem[]
}

// 这些设置只改变当前账号的公告呈现，不会改变已读记录或关闭登录安全提示。
export interface NoticePreferences {
  popup: boolean // 自动弹出
  banners: boolean // 页面横幅
  moving: boolean // 滚动动画
  badge: boolean // 铃铛未读数
}
export interface PersonalProfile {
  number: string // 账号的稳定编号
  username: string
  nickname: string
  department?: string
  contact?: { phone?: string; email?: string; joined?: string; lastLogin?: string }
  avatar: string // 裁剪后的头像，空字符串使用姓名
  preferences: NoticePreferences
}
export interface LoginDevice {
  id: string // 一次登录的编号
  label: string // 平台与浏览器
  signedInAt: number // 登录时间，毫秒
  current: boolean // 当前窗口所属登录
}

export type HumanMode = 'slider' | 'select' | 'order'
export interface HumanQuestion {
  id: string // 一次性题号
  mode: HumanMode
  prompt: string // 操作提示
  image: string // 缺口背景或九宫格
  piece: string // 透明拼图片
}
export interface FactorState {
  installed: boolean // 数据表就绪
  configured: boolean // 服务端密钥就绪
  bound: boolean // 本人已启用
  remaining: number // 剩余恢复码数
}
export interface FactorSetup { id: string; qr: string; secret: string }

export function createAuthApi(client: HttpClient) {
  return {
    challenge: {
      load: (mode: HumanMode, signal: AbortSignal) => client.get<HumanQuestion>('/auth/challenge', { mode }, signal),
      verify: (id: string, answer: string, purpose: 'password' | 'bark', username: string) =>
        client.post<string>('/auth/challenge', { id, answer, purpose, username }),
    },
    factor: {
      state: (signal: AbortSignal) => client.get<FactorState>('/auth/factor', undefined, signal),
      start: (password: string) => client.post<FactorSetup>('/auth/factor/start', { password }),
      check: (id: string, code: string) => client.post<string[]>('/auth/factor/check', { id, code }),
      enable: (id: string, saved: boolean) => client.post<void>('/auth/factor/enable', { id, saved }),
      cancel: (id: string) => client.delete<void>('/auth/factor/setup/' + encodeURIComponent(id)),
      remove: (password: string, code: string) => client.post<void>('/auth/factor/remove', { password, code }),
      login: (id: string, code: string) => client.post<LoginResponse>('/auth/factor/login', { id, code }),
    },
    profile: {
      get: (signal: AbortSignal) => client.get<PersonalProfile>('/auth/profile', undefined, signal),
      rename: (nickname: string) => client.put<void>('/auth/profile/name', { nickname }),
      avatar: (data: string) => client.put<string>('/auth/profile/avatar', { data }),
      preferences: (body: NoticePreferences) => client.put<void>('/auth/profile/preferences', body),
      devices: (signal: AbortSignal) => client.get<LoginDevice[]>('/auth/profile/devices', undefined, signal),
      signOut: (id: string) => client.delete<void>(`/auth/profile/devices/${encodeURIComponent(id)}`),
    },
    setupState: () => client.get<SetupState>('/auth/setup'),
    initialize: (body: SetupRequest) => client.post<void>('/auth/setup', body),
    sendCode: (body: Omit<LoginRequest, 'password'>) => client.post<void>('/auth/bark/code', body),
    codeLogin: (body: CodeRequest) => client.post<LoginResponse>('/auth/bark/login', body),
    barkSettings: () => client.get<BarkSettings>('/auth/bark'),
    updateBark: (body: BarkChange) => client.put<BarkSettings>('/auth/bark', body),
    captcha: () => client.get<CaptchaResponse>('/auth/captcha'),
    login: (body: LoginRequest) => client.post<LoginResponse>('/auth/login', body),
    me: () => client.get<CurrentUser>('/auth/me'),
    routes: () => client.get<RoutesResponse>('/auth/routes'),
    changePassword: (body: ChangePasswordRequest) => client.put<void>('/auth/password', body),
    logout: () => client.post<void>('/auth/logout'),
  }
}
