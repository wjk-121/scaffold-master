import assert from 'node:assert/strict'
import test from 'node:test'
import { ApiError, createHttpClient } from '../http.ts'
import { createSystemApi } from '../system.ts'

// 模拟浏览器分两次收到二进制文件。中文或压缩内容按字节计算，不能按字符串长度换算。
function file(headers: Record<string, string>) {
  return new Response(new ReadableStream({
    start(controller) {
      controller.enqueue(new Uint8Array([1, 2]))
      controller.enqueue(new Uint8Array([3, 4, 5]))
      controller.close()
    },
  }), { headers: { 'content-type': 'text/csv', ...headers } })
}

test('导出转交取消信号，逐块报告真实字节并保留文件类型', async () => {
  const controller = new AbortController()
  const client = createHttpClient({ fetcher: async (url, init) => {
    assert.equal(init?.signal, controller.signal)
    assert.equal(url, '/api/system/posts/export?status=1')
    return file({ 'content-length': '5' })
  } })
  const calls: unknown[] = []
  const data = await createSystemApi(client).posts.export({ status: 1 }, {
    signal: controller.signal, onProgress: (...args) => calls.push(args),
  })
  assert.deepEqual(calls, [[0, 5], [2, 5], [5, 5]])
  assert.equal(data.type, 'text/csv')
  assert.deepEqual([...new Uint8Array(await data.arrayBuffer())], [1, 2, 3, 4, 5])
})

test('未知长度、压缩传输只报告已接收量', async () => {
  for (const headers of [{}, { 'content-length': '20', 'content-encoding': 'gzip' }]) {
    const client = createHttpClient({ fetcher: async () => file(headers) })
    const calls: unknown[] = []
    await client.download('/sample', {}, { onProgress: (...args) => calls.push(args) })
    assert.deepEqual(calls, [[0, undefined], [2, undefined], [5, undefined]])
  }
})

test('文件截断或导出接口返回业务错误时，不给浏览器交付错误文件', async () => {
  const client = createHttpClient({ fetcher: async () => file({ 'content-length': '6' }) })
  await assert.rejects(client.download('/sample', {}, { onProgress() {} }), /文件接收不完整/)
  const failure = createHttpClient({ fetcher: async () => Response.json({ code: 403, message: '无权导出' }) })
  await assert.rejects(failure.download('/sample'), ApiError)
})

test('服务端明确标记的 JSON 附件仍按原文件下载', async () => {
  const client = createHttpClient({ fetcher: async () => Response.json({ rows: 1 }, {
    headers: { 'content-disposition': 'attachment; filename="report.json"' },
  }) })
  assert.equal(await (await client.download('/sample')).text(), '{"rows":1}')
})

test('列表和树形列表使用相同取消信号，不把它放进查询字符串', async () => {
  const controller = new AbortController()
  const system = createSystemApi(createHttpClient({ fetcher: async (url, init) => {
    assert.equal(init?.signal, controller.signal)
    assert.ok(String(url).endsWith('?status=0'))
    return Response.json({ code: 200, data: [] })
  } }))
  await system.users.list({ status: 0 }, controller.signal)
  await system.depts.tree({ status: 0 }, controller.signal)
})
