import { onScopeDispose, reactive, watch, type WatchSource } from 'vue'
import { ApiError } from '../api/http.ts'

export type ToastTone = 'ok' | 'info' | 'warning' | 'danger' | 'partial'
export interface ToastItem { id: number; msg: string; tone: ToastTone; duration: number; undo?: () => void }

export const toasts = reactive<ToastItem[]>([])

/* 每条提示的剩余时间：悬停提示堆时暂停，移开后按剩余时间继续 */
const timers = new Map<number, { handle: number; endsAt: number; remaining: number }>()
let paused = false
let seed = 0

function dismiss(id: number) {
  const index = toasts.findIndex(t => t.id === id)
  if (index !== -1) toasts.splice(index, 1)
  const timer = timers.get(id)
  if (timer) window.clearTimeout(timer.handle)
  timers.delete(id)
}

function schedule(id: number, ms: number) {
  timers.set(id, { handle: paused ? 0 : window.setTimeout(() => dismiss(id), ms), endsAt: Date.now() + ms, remaining: ms })
}

export function pushToast(msg: string, tone: ToastTone = 'ok') {
  addToast(msg, tone)
}

function addToast(msg: string, tone: ToastTone, undo?: () => void) {
  // 相同内容只留最新一条。错误和部分成功保留到用户关闭，普通消息按等级计时。
  const duplicate = toasts.find(t => t.tone === tone && t.msg === msg)
  if (duplicate) dismiss(duplicate.id)
  const id = ++seed
  const duration = undo ? 8000 : { ok: 3000, info: 4000, warning: 5500, danger: 0, partial: 0 }[tone]
  toasts.push({ id, msg, tone, duration, undo })
  if (duration) schedule(id, duration)
  return id
}

// 只恢复本页尚未提交的操作。数据来源、选中项或草稿再次变化时立刻作废，避免旧内容覆盖新操作。
export function useUndo(sources: WatchSource[]) {
  let id: number | undefined
  function invalidate() {
    if (id !== undefined) dismiss(id)
    id = undefined
  }
  watch(sources, invalidate, { flush: 'sync' })
  onScopeDispose(invalidate)
  return (message: string, restore: () => void) => {
    invalidate()
    id = addToast(message, 'info', restore)
  }
}

// 退场动画还在播放时可能再次点击，先移除记录再执行，过期或已关闭的按钮不能重复恢复。
export function undoToast(id: number) {
  const action = toasts.find(t => t.id === id)?.undo
  if (!action) return
  dismiss(id)
  action()
  pushToast('已撤销上一步操作')
}

export function pauseToasts() {
  if (paused) return
  paused = true
  timers.forEach((timer) => {
    window.clearTimeout(timer.handle)
    timer.remaining = Math.max(0, timer.endsAt - Date.now())
  })
}

export function resumeToasts() {
  if (!paused) return
  paused = false
  timers.forEach((timer, id) => schedule(id, Math.max(600, timer.remaining)))
}

/** 进入新账号时移除上一页的提示和计时器，不把身份信息带入下一个页面。 */
export function clearToasts() {
  toasts.slice().forEach(item => dismiss(item.id))
  paused = false
}

export { dismiss as dismissToast }

/** 统一的失败提示：后端返回的业务消息优先，其次给出兜底文案 */
export function toastError(error: unknown, fallback: string) {
  pushToast(error instanceof ApiError ? error.message : fallback, 'danger')
  // 记住这一次提示的编号。可恢复的查询成功后只收起自己的旧错误，其他调用仍按原规则手动关闭。
  const id = seed
  return () => dismiss(id)
}
