import { ref } from 'vue'
import type { Notice } from '@/api'

// 发布表单和公告中心显示同一组名称。键名只允许专用前缀和 13 位时间编号，与服务端保持一致。
export const noticeModes: Array<{ value: Notice['mode']; label: string }> = [
  { value: 'static', label: '静态横幅' },
  { value: 'scroll', label: '滚动横幅' },
  { value: 'popup', label: '弹窗公告' },
]

export function noticeMode(key: string) {
  const mode = /^notice\.public\.(static|scroll|popup)\.\d{13}$/.exec(key)?.[1]
  return noticeModes.find(item => item.value === mode)
}

// 只有管理员实际保存、撤回成功时才更新。其他用户在进入后台或打开公告中心时取最新结果。
export const noticeRevision = ref(0)
