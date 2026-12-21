import test from 'node:test'
import assert from 'node:assert/strict'
import { effectScope, ref } from 'vue'
import { confirm, confirmClearLog, pendingConfirm, settleConfirm, removeReviewed } from '../../composables/confirm.ts'
import { clearToasts, dismissToast, toasts, undoToast, useUndo } from '../../composables/toast.ts'
import { changesOf, permissionChanges, reviewSelection } from '../review.ts'
import { isSensitiveKey } from '../configValue.ts'

test('敏感参数更名时新旧键名均可用于判断，普通配置仍展示差异', () => {
  for (const key of ['api_key', 'api-key', 'api.key', 'accessKey', 'private_key', 'auth.token']) {
    assert.equal(isSensitiveKey(key), true)
  }
  assert.equal(isSensitiveKey('sys.site.name'), false)
})

// 对比使用显式字段，不能混入未修改的数据或敏感原文。零值与空值要分别呈现。
test('字段比对隐藏敏感值并保留零值', () => {
  const changes = changesOf([['顺序', 1, '1'], ['数量', 0, ''], ['密钥', 'before-secret', 'after-secret', true]])
  assert.deepEqual(changes, [
    { label: '数量', before: '0', after: '（空）' },
    { label: '密钥', before: '已隐藏', after: '已修改' },
  ])
})

test('权限对比只列出发生变化的菜单路径', () => {
  const tree = [{ id: 1, name: '岗位', children: [{ id: 2, name: '编辑' }] }]
  assert.deepEqual(permissionChanges(tree, [1, 3], [1, 2]), [
    { label: '权限编号 3', before: '允许', after: '未授权' },
    { label: '岗位 / 编辑', before: '未授权', after: '允许' },
  ])
})

test('受保护、重复和失效的编号不参与执行', () => {
  const rows = [{ id: 1, protectedAccount: 1 }, { id: 2, protectedAccount: 0 }]
  assert.deepEqual(reviewSelection([1, 2, '2', 9], rows), { targets: [rows[1]], skipped: 2 })
})

test('新的确认会取消旧操作，旧按钮无法提交新操作', async () => {
  const first = confirm({ title: '删除', message: '旧操作', danger: true })
  const old = pendingConfirm.value
  assert.equal(old?.level, 'danger')
  const next = confirm({ title: '修改', message: '新操作' })
  assert.equal(await first, false)
  settleConfirm(true, old)
  assert.equal(pendingConfirm.value?.title, '修改')
  settleConfirm(false)
  assert.equal(await next, false)
})

test('清空必须完整匹配当前日志名称，不接受其他日志的核对文字', async () => {
  const work = confirmClearLog('登录日志')
  const current = pendingConfirm.value
  for (const wrong of [undefined, true, '清空操作日志', '清空登录日志 ']) {
    settleConfirm(true, current, wrong)
    assert.equal(pendingConfirm.value, current)
  }
  settleConfirm(true, current, '清空登录日志')
  assert.equal(await work, true)
})

test('高风险操作不勾选不能执行，取消后没有写入', async () => {
  let calls = 0
  const operation = removeReviewed('岗位', [2, 3], String, async () => { calls++ })
  settleConfirm(true)
  assert.ok(pendingConfirm.value)
  settleConfirm(false)
  assert.equal(await operation, false)
  assert.equal(calls, 0)
})

test('批量执行按确认时的对象去重，部分失败准确提示', async () => {
  const selected = [1, 2, 2]
  const calls: number[] = []
  const operation = removeReviewed('岗位', selected, String, async id => {
    calls.push(id)
    if (id === 2) throw new Error('模拟请求失败')
  })
  selected.push(3)
  assert.deepEqual(pendingConfirm.value?.targets, ['1', '2'])
  settleConfirm(true, pendingConfirm.value, true)
  await operation
  assert.deepEqual(calls, [1, 2])
  assert.equal(toasts[0].tone, 'partial')
  assert.match(toasts[0].msg, /成功 1 项，失败 1 项/)
  clearToasts()
})

test('撤销仅执行一次，新选择、关闭提示和离开页面都会使旧入口失效', t => {
  // 只模拟通知需要的计时器。用例退出时清空所有计时和提示。
  const scope = effectScope()
  const previous = Object.getOwnPropertyDescriptor(globalThis, 'window')
  Object.defineProperty(globalThis, 'window', { value: { setTimeout, clearTimeout }, configurable: true })
  t.after(() => {
    scope.stop()
    clearToasts()
    if (previous) Object.defineProperty(globalThis, 'window', previous)
    else Reflect.deleteProperty(globalThis, 'window')
  })
  const value = ref(0)
  const offer = scope.run(() => useUndo([value]))!
  let calls = 0
  function issue() {
    offer('已取消选择', () => { calls++ })
    const toast = toasts.at(-1)!
    assert.equal(toast.duration, 8000)
    return toast.id
  }
  const first = issue()
  undoToast(first)
  undoToast(first)
  const second = issue()
  value.value++
  undoToast(second)
  const third = issue()
  dismissToast(third)
  undoToast(third)
  const fourth = issue()
  scope.stop()
  undoToast(fourth)
  assert.equal(calls, 1)
})
