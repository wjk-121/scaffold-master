import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'
import { fileURLToPath, URL } from 'node:url'
import { APP } from './src/data/index'

const apiProxyTarget = process.env.VITE_API_PROXY_TARGET || 'http://localhost:18081'

export default defineConfig({
  plugins: [vue(), {
    // 浏览器拿到 HTML 时就显示本项目的名字。按纯文字写入，品牌含 & 或尖括号也不会被当作标签。
    name: 'app-title',
    transformIndexHtml: {
      order: 'pre',
      handler(html) {
        const title = APP.name.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
        return html.replace('<!--app-name-->', () => title)
      },
    },
  }],
  resolve: {
    alias: {
      '@': fileURLToPath(new URL('./src', import.meta.url)),
    },
  },
  server: {
    port: 5173,
    // 双击启动可以关闭浏览器自动弹出，单独运行 npm run dev 仍按原习惯打开。
    open: process.env.AUTO_OPEN_BROWSER !== 'false',
    proxy: {
      '/api': {
        target: apiProxyTarget,
        // 保留真实访问的主机名。局域网请求经过本机代理时，额外标记为远程，避免误开初始化权限。
        changeOrigin: false,
        configure(proxy) {
          proxy.on('proxyReq', (upstream, request) => {
            if (!['127.0.0.1', '::1', '::ffff:127.0.0.1'].includes(request.socket.remoteAddress ?? '')) {
              upstream.setHeader('X-Scaffold-Remote', '1')
            }
          })
        },
      },
    },
  },
})
