import test from 'node:test'
import assert from 'node:assert/strict'
import { effectScope } from 'vue'
import { ApiError } from '../../api/http.ts'
import { useResource, useTask } from '../../composables/task.ts'
import { progressPercent, formatBytes } from '../progress.ts'

// 这些用例只在内存里运行，不会连接后台、写入文件或生成下载。
test('已知总量才允许报百分比，最后一块到达前不能提前报满', () => {
  assert.equal(progressPercent(0, 100), 0)
  assert.equal(progressPercent(9999, 10000), 99)
  assert.equal(progressPercent(42, 42), 100)
  for (const pair of [[1, undefined], [1, 0], [3, 2], [-1, 3], [NaN, 3], [3, Infinity]]) {
    assert.equal(progressPercent(pair[0], pair[1]), undefined)
  }
  assert.equal(formatBytes(0), '0 B')
  assert.equal(formatBytes(1536), '1.5 KB')
  assert.equal(formatBytes(1048576), '1.0 MB')
})

test('短请求不闪出进度条，长请求可停止，迟到结果不再交付', async t => {
  const scope = effectScope()
  t.after(() => scope.stop())
  const task = scope.run(() => useTask())!
  let value = 0
  await task.run(async () => 1, data => { value = data })
  assert.equal(task.visible, false)
  const pending = Promise.withResolvers<number>()
  let current: AbortSignal
  const work = task.run(({ signal }) => { current = signal; return pending.promise }, data => { value = data })
  assert.equal(task.loading, true)
  assert.equal(task.visible, false)
  await new Promise(resolve => setTimeout(resolve, 350))
  assert.equal(task.visible, true)
  task.cancel()
  assert.equal(current!.aborted, true)
  assert.equal(task.cancelled, true)
  pending.resolve(5)
  await work
  assert.equal(value, 1)
  assert.equal(task.visible, false)
})

test('连续切换统计范围，旧请求失败不改写最新数据，也不弹错', async t => {
  const scope = effectScope()
  t.after(() => scope.stop())
  const stats = scope.run(() => useResource<string>())!
  const previous = Promise.withResolvers<string>()
  const old = stats.load(() => previous.promise, '24h')
  await stats.load(async () => '新结果', '7d')
  previous.reject(new Error('过期'))
  await old
  assert.equal(stats.data.value, '新结果')
  assert.equal(stats.task.error, '')
  const latest = stats.load(async () => '最新结果', '30d')
  assert.equal(stats.data.value, null)
  await latest
  assert.equal(stats.data.value, '最新结果')
})

test('失败保留上次结果，重复点重试只重发一次，恢复后清掉对应错误', async t => {
  const scope = effectScope()
  t.after(() => scope.stop())
  let attempts = 0
  let errors = 0
  const stats = scope.run(() => useResource<number>(() => { errors++; return () => { errors-- } }))!
  await stats.load(async () => 8)
  await stats.load(async () => {
    if (++attempts === 1) throw new ApiError('稍后再试', 503, 503)
    return 10
  })
  assert.equal(stats.data.value, 8)
  assert.equal(stats.task.error, '稍后再试')
  assert.equal(errors, 1)
  await Promise.all([stats.task.retry(), stats.task.retry()])
  assert.equal(attempts, 2)
  assert.equal(stats.data.value, 10)
  assert.equal(errors, 0)
  assert.equal(stats.task.error, '')
})

test('没有读取权限时清除旧结果，离开页面后不再接收进度和重试', async () => {
  const scope = effectScope()
  const stats = scope.run(() => useResource<number>())!
  await stats.load(async () => 10)
  await stats.load(async () => { throw new ApiError('禁止读取', 403, 200) })
  assert.equal(stats.task.updatedAt, 0)
  assert.equal(stats.data.value, null)
  const pending = Promise.withResolvers<number>()
  let report: (n: number) => void
  let runs = 0
  const work = stats.task.run(context => { report = context.onProgress; runs++; return pending.promise }, () => assert.fail())
  scope.stop()
  report!(100)
  pending.resolve(99)
  await work
  await stats.task.retry()
  assert.equal(runs, 1)
  assert.equal(stats.task.received, undefined)
})
