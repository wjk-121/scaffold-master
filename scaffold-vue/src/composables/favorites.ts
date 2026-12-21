import { computed, ref, watch } from 'vue'
import { currentUser, navGroups } from './auth'
import { pushToast } from './toast'

// 只保存菜单路径。每次显示前与当前授权菜单相交，权限变化后旧收藏不会成为额外入口。
const storageKey = computed(() => {
  const id = currentUser.value?.userId ?? currentUser.value?.id
  return id == null ? '' : 'scaffold.favorites.' + id
})
export const favorites = ref<string[]>([])
export const availablePages = computed(() => navGroups.value.flatMap(group =>
  group.items.map(item => ({ ...item, group: group.single ? '' : group.label }))))

watch(storageKey, key => {
  favorites.value = []
  if (!key) return
  try {
    const saved = JSON.parse(localStorage.getItem(key) || '[]')
    if (Array.isArray(saved)) favorites.value = saved.filter(item => typeof item === 'string')
  } catch { /* 存储不可用时仍可以在当前页面收藏。 */ }
}, { immediate: true })

export function toggleFavorite(path: string) {
  if (!storageKey.value || !availablePages.value.some(item => item.path === path)) return
  favorites.value = favorites.value.includes(path) ? favorites.value.filter(item => item !== path) : [...favorites.value, path]
  try { localStorage.setItem(storageKey.value, JSON.stringify(favorites.value)) }
  catch { pushToast('浏览器未允许保存收藏，本次仅在当前页面生效', 'warning') }
}
