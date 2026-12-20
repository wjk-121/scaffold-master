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
  token: string
  expiresIn: number
}

export interface ChangePasswordRequest {
  oldPassword: string
  newPassword: string
}

export interface CurrentUser {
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

export function createAuthApi(client: HttpClient) {
  return {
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
