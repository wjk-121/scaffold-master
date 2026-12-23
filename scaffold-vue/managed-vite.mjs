// 双击启动时沿用项目的 Vite 配置。仅允许本机监听，禁止端口冲突时自动切换。
import { createServer } from 'vite'
import { createInterface } from 'node:readline'

const server = await createServer({
  server: { host: '127.0.0.1', port: Number(process.argv[2]), strictPort: true, open: false },
})

// 只接收父进程持有的输入管道。关闭时让 Vite 释放监听端口、文件监视和开发连接。
const control = createInterface({ input: process.stdin })
control.on('line', line => {
  if (line === 'stop') control.close()
})
control.once('close', async () => {
  await server.close()
  process.exit(0)
})
await server.listen()
server.printUrls()
