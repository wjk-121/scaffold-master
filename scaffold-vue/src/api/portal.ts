import type { HttpClient, QueryParams } from './http'
import type { PageResult } from './system'

/** 系统公告只返回公开的标题、正文和当前登录账号的阅读状态。编号按字符串处理。 */
export interface Notice {
  id: string
  version: string // 内容版本，确认时必须原样带回
  mode: 'static' | 'scroll' | 'popup' // 静态横幅、滚动横幅、弹窗
  title: string
  body: string
  updated: string // 最近修改时间
  read: boolean // 当前版本是否已确认
}

export interface NoticeSource {
  list(signal: AbortSignal): Promise<Notice[]>
  acknowledge(item: Notice): Promise<void>
}

export interface DashboardSummary {
  stats: Array<Record<string, unknown>>
  trend: number[]
  activities: Array<Record<string, unknown>>
  roleDist: Array<{ label: string; value: number }>
  trendTotal: number
  successRate: number
  /** 上一等长周期的登录次数，用于环比 */
  trendPrev: number
  /** 近 7 天按日操作量：date 日期、total 操作数、failed 失败数 */
  dailyOps: Array<{ date: string; total: number; failed: number }>
}

export interface GeneratorFile {
  name: string
  path: string
  code: string
}

export interface GeneratorPreview {
  files: GeneratorFile[]
  activeFile: string
  code: string
}

export interface GeneratorTableUpdate {
  tableComment?: string
  synced?: boolean
}

export interface GeneratorImportRequest {
  tableNames: string[]
}

/** 服务健康：status 运行状态（UP 正常）、time 服务端时间 */
export interface HealthStatus {
  status: string
  time: string
}

export function createPortalApi(client: HttpClient) {
  return {
    health: () => client.get<HealthStatus>('/health'),
    notices: {
      list: (signal: AbortSignal) => client.get<Notice[]>('/notices', undefined, signal),
      acknowledge: (item: Notice) => client.put<void>(`/notices/${item.id}/read`, { version: item.version }),
    } satisfies NoticeSource,
    dashboard: {
      summary: (query?: QueryParams, signal?: AbortSignal) => client.get<DashboardSummary>('/dashboard/summary', query, signal),
    },
    generator: {
      tables: {
        list: (query?: QueryParams, signal?: AbortSignal) => client.get<PageResult<Record<string, unknown>>>('/tool/generator/tables', query, signal),
        importable: (query?: QueryParams, signal?: AbortSignal) => client.get<Record<string, unknown>[]>('/tool/generator/importable-tables', query, signal),
        import: (body: GeneratorImportRequest) => client.post<Record<string, unknown>>('/tool/generator/import', body),
        columns: (id: number, signal?: AbortSignal) => client.get<Record<string, unknown>[]>(`/tool/generator/tables/${id}/columns`, undefined, signal),
        preview: (id: number, signal?: AbortSignal) => client.get<GeneratorPreview>(`/tool/generator/tables/${id}/preview`, undefined, signal),
        update: (id: number, body: GeneratorTableUpdate) => client.put<void>(`/tool/generator/tables/${id}`, body),
        generate: (id: number) => client.post<Record<string, unknown>>(`/tool/generator/tables/${id}/generate`),
        download: (id: number) => client.download(`/tool/generator/tables/${id}/download`),
      },
    },
  }
}
