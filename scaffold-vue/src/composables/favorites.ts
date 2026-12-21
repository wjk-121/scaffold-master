import { computed, ref, watch } from 'vue'
import { currentUser, navGroups } from './auth'
import { pushToast } from './toast'

// 只保存菜单路径。每次显示前与当前授权菜单相交，权限变化后旧收藏不会成为额外入口。
const accountId = computed(() => currentUser.value?.userId ?? currentUser.value?.id)
const storageKey = computed(() => accountId.value == null ? '' : 'scaffold.favorites.' + accountId.value)
export const favorites = ref<string[]>([])
export const availablePages = computed(() => navGroups.value.flatMap(group =>
  group.items.map(item => ({ ...item, group: group.single ? '' : group.label }))))

// 两类菜单记录沿用字符串路径。旧浏览器中损坏或类型不对的数据不能影响登录和菜单显示。
function readPaths(key: string) {
  if (!key) return []
  try {
    const saved: unknown = JSON.parse(localStorage.getItem(key) || '[]')
    if (Array.isArray(saved)) return [...new Set(saved.filter((item): item is string => typeof item === 'string'))]
  } catch { /* 禁止本机存储时，从空列表开始。 */ }
  return []
}

watch(storageKey, key => { favorites.value = readPaths(key) }, { immediate: true })

// 最近访问独立于收藏。旧版共用记录无法判断属于谁，保留原数据，不把它分给当前账号。
export function useRecentPages(path: () => string) {
  const recent = ref<string[]>([])
  const key = computed(() => accountId.value == null ? '' : 'scaffold.recent.' + accountId.value)
  watch(key, value => { recent.value = readPaths(value).slice(0, 5) }, { immediate: true })
  watch([key, path, availablePages], ([value, current, pages]) => {
    // 仅存授权菜单中的路径，不保存查询参数、搜索词或详情数据。
    if (!value || !pages.some(page => page.path === current)) return
    recent.value = [current, ...recent.value.filter(item => item !== current)].slice(0, 5)
    try { localStorage.setItem(value, JSON.stringify(recent.value)) }
    catch { /* 保留本次打开期间的顺序。 */ }
  }, { immediate: true })
  return recent
}

export function toggleFavorite(path: string) {
  if (!storageKey.value || !availablePages.value.some(item => item.path === path)) return
  favorites.value = favorites.value.includes(path) ? favorites.value.filter(item => item !== path) : [...favorites.value, path]
  try { localStorage.setItem(storageKey.value, JSON.stringify(favorites.value)) }
  catch { pushToast('浏览器未允许保存收藏，本次仅在当前页面生效', 'warning') }
}
