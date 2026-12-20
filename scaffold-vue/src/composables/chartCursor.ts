import { computed, onBeforeUnmount, ref, watch, type Ref } from 'vue'
import { inspect, dismissInspection } from './inspection'
import { chartIndex } from '@/utils/inspection'

// 每张图只占一个 Tab 位置。鼠标、触屏和方向键改变同一个下标，朗读内容取自同一条数据。
export function useChartCursor(
  box: Ref<HTMLElement | null>,
  count: () => number,
  name: () => string,
  describe: (index: number) => string,
) {
  const hover = ref<number | null>(null)
  const clear = () => dismissInspection(box.value)
  function read(index: number) {
    if (!box.value || index < 0 || index >= count()) return
    inspect(box.value, () => { hover.value = null })
    hover.value = index
  }

  // 数据缩短或清空时收起旧读数，避免把上一批数据的下标套给新图。
  watch(count, clear)
  onBeforeUnmount(clear)
  function onKeydown(event: KeyboardEvent) {
    if (event.altKey || event.ctrlKey || event.metaKey) return
    const index = chartIndex(event.key, hover.value ?? 0, count())
    if (index === null) return
    event.preventDefault()
    read(index)
  }

  // 手机点按松手时也会发出 pointerleave，只在鼠标离开时收起。触屏靠点别处或滚动收起。
  const cursorAttrs = computed(() => count() ? {
    role: 'slider',
    tabindex: 0,
    'aria-label': name() + '，方向键逐项查看，Home 和 End 跳到首尾',
    'aria-valuemin': 1,
    'aria-valuemax': count(),
    'aria-valuenow': (hover.value ?? 0) + 1,
    'aria-valuetext': describe(hover.value ?? 0),
    onFocus: () => { if (box.value?.matches(':focus-visible')) read(0) },
    onBlur: clear,
    onPointerleave: (event: PointerEvent) => { if (event.pointerType === 'mouse') clear() },
    onKeydown,
  } : { role: 'img', 'aria-label': '暂无数据' })
  return { hover, read, cursorAttrs }
}
