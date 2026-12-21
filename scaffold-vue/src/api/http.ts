export interface ApiResponse<T> {
  code: number
  message: string
  data: T
  traceId?: string
}

export interface HttpClientOptions {
  baseUrl?: string
  tokenProvider?: () => string | null
  fetcher?: typeof fetch
}

/** 下载可选项。取消只负责停止本次接收，不能据此判断服务器是否已经生成文件。 */
export interface DownloadOptions {
  signal?: AbortSignal
  onProgress?: (received: number, total?: number) => void
}

export interface HttpClient {
  get<T>(path: string, query?: QueryParams, signal?: AbortSignal): Promise<T>
  post<T>(path: string, body?: unknown): Promise<T>
  put<T>(path: string, body?: unknown): Promise<T>
  delete<T>(path: string): Promise<T>
  download(path: string, query?: QueryParams, options?: DownloadOptions): Promise<Blob>
}

export type QueryParams = Record<string, string | number | boolean | null | undefined>

export class ApiError extends Error {
  code: number
  status: number
  traceId?: string

  constructor(message: string, code: number, status: number, traceId?: string) {
    super(message)
    this.name = 'ApiError'
    this.code = code
    this.status = status
    this.traceId = traceId
  }
}

let unauthorizedHandler: (() => void) | null = null

/** 登录失效（401）时的统一处理，由路由层注册 */
export function setUnauthorizedHandler(handler: (() => void) | null) {
  unauthorizedHandler = handler
}

export function createHttpClient(options: HttpClientOptions = {}): HttpClient {
  const baseUrl = normalizeBaseUrl(options.baseUrl ?? defaultBaseUrl())
  const tokenProvider = options.tokenProvider ?? authSession.token
  const fetcher = options.fetcher ?? fetch

  async function request<T>(method: string, path: string, body?: unknown, query?: QueryParams, signal?: AbortSignal): Promise<T> {
    const headers: Record<string, string> = { Accept: 'application/json' }
    const token = tokenProvider()
    if (token) headers.Authorization = `Bearer ${token}`
    const init: RequestInit = { method, headers, signal }
    if (body !== undefined) {
      headers['Content-Type'] = 'application/json'
      init.body = JSON.stringify(body)
    }

    const response = await fetcher(buildUrl(baseUrl, path, query), init)
    const payload = await parseJson<ApiResponse<T>>(response)
    if (!response.ok || payload.code !== 200) {
      if ((payload.code === 401 || response.status === 401) && token && token === tokenProvider()) unauthorizedHandler?.()
      throw new ApiError(payload.message || '请求失败', payload.code || response.status, response.status, payload.traceId)
    }
    return payload.data
  }

  async function download(path: string, query?: QueryParams, options: DownloadOptions = {}): Promise<Blob> {
    const headers: Record<string, string> = { Accept: 'text/csv,application/octet-stream,*/*' }
    const token = tokenProvider()
    if (token) headers.Authorization = `Bearer ${token}`

    const response = await fetcher(buildUrl(baseUrl, path, query), { method: 'GET', headers, signal: options.signal })
    // 导出接口失败时也可能用 HTTP 200 返回业务错误，不能把错误信息当成文件保存。
    const attachment = response.headers.get('content-disposition')?.toLowerCase().startsWith('attachment')
    if (!response.ok || (!attachment && response.headers.get('content-type')?.includes('application/json'))) {
      const payload = await parseJson<ApiResponse<unknown>>(response)
      if ((payload.code === 401 || response.status === 401) && token && token === tokenProvider()) unauthorizedHandler?.()
      throw new ApiError(payload.message || '下载失败', payload.code || response.status, response.status, payload.traceId)
    }
    if (!response.body || !options.onProgress) return response.blob()

    // 浏览器会自动解压。压缩前后的大小无法直接相除，这时只报告已收到的字节数。
    const length = Number(response.headers.get('content-length'))
    const encoding = response.headers.get('content-encoding')
    const total = (!encoding || encoding === 'identity') && Number.isSafeInteger(length) && length > 0 ? length : undefined
    const reader = response.body.getReader()
    const chunks: Uint8Array[] = []
    let received = 0
    try {
      options.onProgress(0, total)
      while (true) {
        const { done, value } = await reader.read()
        if (done) break
        chunks.push(value)
        received += value.byteLength
        if (total && received > total) throw new Error('文件大小与响应不符')
        options.onProgress(received, total)
      }
      if (total && received !== total) throw new Error('文件接收不完整')
      return new Blob(chunks, { type: response.headers.get('content-type') ?? '' })
    } catch (error) {
      // 大小异常或接收中断时，释放还没读完的响应体，保留本次失败原因给上层处理。
      await reader.cancel().catch(() => {})
      throw error
    } finally {
      reader.releaseLock()
    }
  }

  return {
    get: (path, query, signal) => request('GET', path, undefined, query, signal),
    post: (path, body) => request('POST', path, body),
    put: (path, body) => request('PUT', path, body),
    delete: (path) => request('DELETE', path),
    download,
  }
}

function normalizeBaseUrl(value: string) {
  return value.endsWith('/') ? value.slice(0, -1) : value
}

function defaultBaseUrl() {
  return ((import.meta as ImportMeta & { env?: { VITE_API_BASE_URL?: string } }).env?.VITE_API_BASE_URL) || '/api'
}

function buildUrl(baseUrl: string, path: string, query?: QueryParams) {
  const normalizedPath = path.startsWith('/') ? path : `/${path}`
  const queryString = query ? toQueryString(query) : ''
  return `${baseUrl}${normalizedPath}${queryString ? `?${queryString}` : ''}`
}

function toQueryString(query: QueryParams) {
  const params = new URLSearchParams()
  Object.entries(query).forEach(([key, value]) => {
    if (value !== undefined && value !== null && value !== '') {
      params.set(key, String(value))
    }
  })
  return params.toString()
}

async function parseJson<T>(response: Response): Promise<T> {
  const text = await response.text()
  if (!text) {
    return { code: response.status, message: response.statusText, data: null } as T
  }
  return JSON.parse(text) as T
}

import { authSession } from './session.ts'

export const httpClient = createHttpClient()
