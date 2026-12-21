import { shallowRef } from 'vue'
import { changesOf, type Change } from '../utils/review.ts'
import { pushToast } from './toast.ts'

/* 全局确认框：const ok = await confirm({ ... })。由 ConfirmHost 统一渲染。 */
export interface ConfirmOptions {
  title: string
  message: string
  confirmText?: string
  danger?: boolean
  /** 说明、普通确认、危险操作、二次核对。未指定时沿用原 danger 设置。 */
  level?: 'notice' | 'normal' | 'danger' | 'critical'
  targets?: string[]
  changes?: Change[]
  /** 只有全量清空等操作需要输入指定文字。普通批量删除只需核对并勾选。 */
  phrase?: string
}

interface PendingConfirm extends ConfirmOptions {
  resolve: (ok: boolean) => void
}

export const pendingConfirm = shallowRef<PendingConfirm | null>(null)

export function confirm(options: ConfirmOptions): Promise<boolean> {
  pendingConfirm.value?.resolve(false)
  return new Promise(resolve => {
    // 固定本次用户看到的内容。底层页面重新取数时，弹窗内的对象不能跟着变化。
    pendingConfirm.value = {
      ...options, resolve,
      level: options.phrase ? 'critical' : options.level ?? (options.danger ? 'danger' : 'normal'),
      targets: options.targets?.slice(), changes: options.changes?.map(row => ({ ...row })),
    }
  })
}

// 最终提交前再次检查当前弹窗及核对结果，避免旧窗口退场期间的点击误确认下一项。
export function settleConfirm(ok: boolean, expected = pendingConfirm.value, proof?: string | boolean) {
  const current = pendingConfirm.value
  if (!current || current !== expected) return
  if (ok && current.level === 'critical' && proof !== (current.phrase || true)) return
  pendingConfirm.value = null
  current.resolve(ok)
}

/** 清空不受当前分页或查询条件约束，不把筛选后的条数当作全部记录数。 */
export function confirmClearLog(label: string) {
  return confirm({
    level: 'critical', title: '清空' + label, confirmText: '确认清空', phrase: '清空' + label,
    targets: ['全部' + label + '（所有页，包含筛选之外的记录）'],
    message: '清空后无法恢复。如果需要留档，请先取消并导出。',
  })
}

// 对比只接收指定字段，未改动时沿用原保存流程。取消确认后，外层表单继续保留输入。
export function confirmChanges(target: string, fields: Parameters<typeof changesOf>[0]) {
  const changes = changesOf(fields)
  if (!changes.length) return Promise.resolve(true)
  return confirm({ title: '核对修改', message: `请核对「${target}」的 ${changes.length} 项变化。`, changes, confirmText: '确认保存' })
}

// 岗位和日志使用相同的逐条删除接口。只处理已展示的对象，全部返回后再刷新，部分失败也要说明数量。
export async function removeReviewed<T extends string | number>(
  label: string, ids: T[], describe: (id: T) => string, remove: (id: T) => Promise<unknown>,
) {
  const selected = [...new Set(ids)]
  if (!selected.length) return false
  const ok = await confirm({
    level: 'critical', title: '删除' + label, confirmText: '确认删除',
    message: `将删除以下 ${selected.length} 项${label}，删除后无法恢复。`,
    targets: selected.map(describe),
  })
  if (!ok) return false
  const results = await Promise.allSettled(selected.map(async id => remove(id)))
  const failed = results.filter(item => item.status === 'rejected').length
  const done = selected.length - failed
  if (failed) pushToast(`${label}删除结果，成功 ${done} 项，失败 ${failed} 项，请核对列表。`, done ? 'partial' : 'danger')
  else pushToast(`已删除 ${done} 项${label}`)
  return true
}
