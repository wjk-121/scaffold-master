import { onScopeDispose, reactive, shallowRef } from 'vue'
import { ApiError, type DownloadOptions } from '../api/http.ts'

// 只用于查询和文件接收。保存、删除等写操作不能直接重放，避免网络超时后重复写入。
type RequestContext = Required<DownloadOptions>
type ReportError = (error: unknown) => () => void

export function useTask(reportError?: ReportError) {
  let dismissError: (() => void) | undefined
  let active: AbortController | undefined
  let repeat: (() => Promise<void>) | undefined
  let timer: ReturnType<typeof setTimeout> | undefined
  let disposed = false
  const state = reactive({
    loading: false, visible: false, seconds: 0, error: '', updatedAt: 0, cancelled: false,
    // 没收到响应头前连文件大小也未知。0 表示已开始接收，但还没有收到第一块内容。
    received: undefined as number | undefined,
    total: undefined as number | undefined,
    retry: async () => { if (!state.loading) await repeat?.() },
    cancel: () => {
      if (!active) return
      stop()
      dismissError?.()
      dismissError = undefined
      state.cancelled = true
      state.error = '已停止等待'
    },
    reset,
    run,
  })

  // 先让旧请求失效，再通知浏览器中止。即使某些接入方忽略了 signal，旧结果也不能覆盖新数据。
  function stop() {
    const previous = active
    active = undefined
    previous?.abort()
    clearTimeout(timer)
    state.loading = false
    state.visible = false
  }

  function reset() {
    stop()
    dismissError?.()
    dismissError = undefined
    repeat = undefined
    Object.assign(state, { error: '', updatedAt: 0, seconds: 0, received: undefined, total: undefined, cancelled: false })
  }

  async function run<T>(read: (context: RequestContext) => Promise<T>, accept: (data: T) => void, onDenied?: () => void) {
    if (disposed) return
    stop()
    const controller = new AbortController()
    active = controller
    // 重试使用这一次读请求的参数。接入时先把页码、筛选条件等复制好，避免重试读到正在编辑的值。
    repeat = () => run(read, accept, onDenied)
    Object.assign(state, { loading: true, error: '', seconds: 0, received: undefined, total: undefined, cancelled: false })

    // 短请求只让按钮变忙。达到 300 毫秒才展示占位，按实际经过的时间计秒，后台切回也能对齐。
    const start = performance.now()
    function tick() {
      if (active !== controller) return
      const elapsed = performance.now() - start
      state.visible = true
      state.seconds = Math.floor(elapsed / 1000)
      timer = setTimeout(tick, 1000 - elapsed % 1000)
    }
    timer = setTimeout(tick, 300)
    try {
      const result = await read({
        signal: controller.signal,
        onProgress(received, total) {
          if (active === controller) Object.assign(state, { received, total })
        },
      })
      if (active !== controller) return
      accept(result)
      dismissError?.()
      dismissError = undefined
      state.updatedAt = Date.now()
      repeat = undefined
    } catch (error) {
      if (active !== controller) return
      // 权限变动后清空上一份结果，避免把已经失去权限的内容作为旧数据继续展示。
      if (error instanceof ApiError && [error.code, error.status].some(code => code === 401 || code === 403)) {
        state.updatedAt = 0
        onDenied?.()
      }
      state.error = error instanceof ApiError ? error.message
        : typeof navigator !== 'undefined' && navigator.onLine === false ? '网络已断开，连接恢复后请重试'
          : '请求未完成，请检查网络或稍后重试'
      dismissError?.()
      dismissError = reportError?.(error)
    } finally {
      if (active === controller) {
        clearTimeout(timer)
        active = undefined
        state.loading = false
        state.visible = false
      }
    }
  }

  onScopeDispose(() => { disposed = true; reset() })
  return state
}

export type TaskState = ReturnType<typeof useTask>

// 图表、抽屉等独立读取的区域各用一个实例。切换统计范围或字典时先清旧值，避免新标题配旧数据。
export function useResource<T>(reportError?: ReportError) {
  const data = shallowRef<T | null>(null)
  const task = useTask(reportError)
  let key: unknown
  function clear() { data.value = null }
  function load(read: (signal: AbortSignal) => Promise<T>, nextKey?: unknown) {
    if (key !== nextKey) {
      task.reset()
      clear()
      key = nextKey
    }
    return task.run(({ signal }) => read(signal), result => { data.value = result }, clear)
  }
  return { task, data, load }
}
