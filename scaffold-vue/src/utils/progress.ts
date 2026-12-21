// 进度只按同一单位的已完成量和总量计算。总量不明、没有可计数的工作时，界面显示流动条。
export function progressPercent(done?: number, total?: number) {
  if (done == null || !Number.isFinite(done) || !total || !Number.isFinite(total) || total <= 0 || done < 0 || done > total) return undefined
  return done === total ? 100 : Math.min(99, Math.floor(done / total * 100))
}

// 文件接收和取消提示共用同一份大小说明，避免将“已接收”描述成“已保存”。
export function formatBytes(value: number) {
  if (value < 1024) return `${value} B`
  if (value < 1024 * 1024) return `${(value / 1024).toFixed(1)} KB`
  return `${(value / 1024 / 1024).toFixed(1)} MB`
}
