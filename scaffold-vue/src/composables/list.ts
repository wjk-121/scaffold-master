import { reactive, ref, shallowRef, toRef, type Ref } from 'vue'
import type { DownloadOptions, PageResult, QueryParams } from '@/api'
import { useTask, type TaskState } from './task'
import { downloadBlob } from '@/utils/download'
import { pushToast, toastError } from './toast'

/* ============================================================
   列表页通用逻辑：查询、重置、服务端分页、导出、勾选。
   页面只声明「怎么取数据」「怎么导出」和查询字段的初始值。
   ============================================================ */

export interface ListPageOptions<Row, Query extends Record<string, unknown>> {
  /** 查询字段初始值，重置时回到这里 */
  query: Query
  fetch: (params: QueryParams, signal: AbortSignal) => Promise<PageResult<Row>>
  /** 导出：返回后端生成的文件；不提供则不显示导出 */
  exporter?: (params: QueryParams, options: DownloadOptions) => Promise<Blob>
  exportName?: string
  pageSize?: number
  /** 查询参数加工：空字符串转 undefined 已内置 */
  toParams?: (query: Query) => QueryParams
  immediate?: boolean
}

export function useListPage<Row extends Record<string, any>, Query extends Record<string, unknown>>(options: ListPageOptions<Row, Query>) {
  const initial = { ...options.query }
  const query = reactive({ ...options.query }) as Query
  const rows = shallowRef<Row[]>([])
  const total = ref(0)
  const page = ref(1)
  const pageSize = ref(options.pageSize ?? 10)
  // 查询与导出各自计时，互不打断。旧页面仍可直接读取 loading、exporting 两个状态。
  const task = useTask(error => toastError(error, '数据加载失败'))
  const download = useTask(error => toastError(error, '导出失败'))
  const loading = toRef(task, 'loading')
  const exporting = toRef(download, 'loading')
  const selected = ref<(string | number)[]>([])
  const filtered = ref(false)

  function params(): QueryParams {
    const source = options.toParams ? options.toParams(query) : (query as QueryParams)
    const result: QueryParams = {}
    Object.entries(source).forEach(([key, value]) => {
      if (value !== '' && value !== null && value !== undefined) result[key] = value as QueryParams[string]
    })
    return result
  }

  // 页码和每页条数跟随成功返回的数据一起更新。翻页失败时，旧内容仍对应原来的页码。
  function requestPage(target: number, size: number) {
    const filters = params()
    return task.run(async ({ signal }) => {
      let pageNum = target
      let data = await options.fetch({ ...filters, pageNum, pageSize: size }, signal)
      // 删除最后一条后回到仍有内容的页。请求被替换时不再补发，避免旧条件影响新查询。
      if (!signal.aborted && !data.rows.length && pageNum > 1 && data.total > 0 && data.total <= (pageNum - 1) * size) {
        pageNum = Math.ceil(data.total / size)
        data = await options.fetch({ ...filters, pageNum, pageSize: size }, signal)
      }
      return { data, pageNum }
    }, ({ data, pageNum }) => {
      rows.value = data.rows
      total.value = data.total
      page.value = data.total ? pageNum : 1
      pageSize.value = size
      filtered.value = Object.keys(filters).length > 0
      selected.value = []
    }, () => {
      rows.value = []
      total.value = 0
      page.value = 1
      selected.value = []
    })
  }

  function load() {
    return requestPage(page.value, pageSize.value)
  }

  function search() {
    return requestPage(1, pageSize.value)
  }

  function reset() {
    Object.assign(query, initial)
    return search()
  }

  function setPage(value: number) {
    return requestPage(value, pageSize.value)
  }

  function setPageSize(value: number) {
    return requestPage(1, value)
  }

  async function exportData() {
    const exporter = options.exporter
    if (!exporter || exporting.value) return
    const filters = params()
    await download.run(context => exporter(filters, context), blob => {
      downloadBlob(blob, options.exportName ?? 'export.csv')
      pushToast('导出文件已生成，已交给浏览器下载', 'ok')
    })
  }

  if (options.immediate !== false) load()

  return {
    query, rows, total, page, pageSize, loading, exporting, selected, filtered, task, download,
    load, search, reset, setPage, setPageSize, exportData,
    canExport: Boolean(options.exporter),
  }
}

/** ListPage 组件接收的列表状态（与具体行类型解耦） */
export interface ListPageState {
  query: Record<string, any>
  rows: Ref<any[]>
  total: Ref<number>
  page: Ref<number>
  pageSize: Ref<number>
  loading: Ref<boolean>
  task: TaskState
  download: TaskState
  filtered: Ref<boolean>
  exporting: Ref<boolean>
  selected: Ref<(string | number)[]>
  load: () => Promise<void>
  search: () => Promise<void>
  reset: () => Promise<void>
  setPage: (value: number) => Promise<void>
  setPageSize: (value: number) => Promise<void>
  exportData: () => Promise<void>
  canExport: boolean
}

/* ── 树形列表（菜单、部门）：不分页，其余能力与 useListPage 一致 ── */
export interface TreeListOptions<Row, Query extends Record<string, unknown>> {
  query: Query
  fetch: (params: QueryParams, signal: AbortSignal) => Promise<Row[]>
  exporter?: (params: QueryParams, options: DownloadOptions) => Promise<Blob>
  exportName?: string
}

export function useTreeListPage<Row extends Record<string, any>, Query extends Record<string, unknown>>(options: TreeListOptions<Row, Query>): ListPageState & { tree: true } {
  const state = useListPage<Row, Query>({
    query: options.query,
    exporter: options.exporter,
    exportName: options.exportName,
    pageSize: Number.MAX_SAFE_INTEGER,
    fetch: async (params, signal) => {
      const { pageNum: _pageNum, pageSize: _pageSize, ...rest } = params
      const rows = await options.fetch(rest, signal)
      const count = (nodes: Row[]): number => nodes.reduce((n, node) => n + 1 + count((node.children ?? []) as Row[]), 0)
      return { rows, total: count(rows), pageNum: 1, pageSize: rows.length }
    },
  })
  return { ...state, tree: true }
}
