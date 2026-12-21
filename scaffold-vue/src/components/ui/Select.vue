<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue'
import Icon from '@/components/Icon.vue'
import { overlayEnter, overlayLeave } from '@/composables/motion'
import { composingKey } from '@/composables/focus'
import { useAnchoredMenu } from '@/composables/anchoredMenu'

export interface SelectOption {
  label: string
  value: string | number
  /** 树形选项的缩进层级 */
  depth?: number
  disabled?: boolean
  hint?: string
  icon?: string
}
type Value = string | number | null | undefined

const props = withDefaults(defineProps<{
  modelValue: Value
  options: Array<SelectOption | string | number>
  placeholder?: string
  filterable?: boolean
  clearable?: boolean
  disabled?: boolean
  invalid?: boolean
  emptyText?: string
}>(), {
  placeholder: '请选择',
  emptyText: '无匹配项',
})
const emit = defineEmits<{ (e: 'update:modelValue', value: Value): void }>()

const trigger = ref<HTMLElement | null>(null)
const menu = ref<HTMLElement | null>(null)
const searchInput = ref<HTMLInputElement | null>(null)
const open = ref(false)
const keyword = ref('')
const activeIndex = ref(-1)
useAnchoredMenu(open, trigger, menu, { minWidth: 160, maxHeight: 300 })
const listId = `sel-${Math.random().toString(36).slice(2, 8)}`

const normalized = computed<SelectOption[]>(() => props.options.map(o =>
  typeof o === 'object' ? o : { label: String(o), value: o }))
const current = computed(() => normalized.value.find(o => o.value === props.modelValue))
const visible = computed(() => {
  const key = keyword.value.trim().toLowerCase()
  return key ? normalized.value.filter(o => o.label.toLowerCase().includes(key)) : normalized.value
})

// 选项变化、重新搜索、第一次展开都先找可用项。禁用项保留可见，不能被回车选中。
const activeId = computed(() => open.value && activeIndex.value >= 0 ? listId + '-' + activeIndex.value : undefined)
function resetActive() {
  const list = visible.value
  const selected = keyword.value ? -1 : list.findIndex(o => o.value === props.modelValue && !o.disabled)
  activeIndex.value = selected >= 0 ? selected : list.findIndex(o => !o.disabled)
  scrollActiveIntoView()
}

async function show() {
  if (props.disabled || open.value) return
  keyword.value = ''
  open.value = true
  resetActive()
  await nextTick()
  if (open.value && props.filterable) searchInput.value?.focus({ preventScroll: true })
}

function hide(refocus = false) {
  if (!open.value) return
  open.value = false
  if (refocus) trigger.value?.focus({ preventScroll: true })
}

function pick(option: SelectOption) {
  if (option.disabled) return
  emit('update:modelValue', option.value)
  hide(true)
}

// 方向键循环跳过禁用项。所有条目都禁用时不显示虚假的高亮。
function move(step: number, fromEdge = false) {
  const list = visible.value
  let index = activeIndex.value
  if (fromEdge || index < 0) index = step > 0 ? -1 : 0
  for (let i = 0; i < list.length; i += 1) {
    index = (index + step + list.length) % list.length
    if (list[index].disabled) continue
    activeIndex.value = index
    scrollActiveIntoView()
    return
  }
  activeIndex.value = -1
}

function scrollActiveIntoView() {
  nextTick(() => menu.value?.querySelector('.select-option.is-active')?.scrollIntoView({ block: 'nearest' }))
}

function onKey(event: KeyboardEvent) {
  if (composingKey(event) || event.defaultPrevented) return
  if (!open.value) {
    if (['ArrowDown', 'ArrowUp', 'Enter', ' '].includes(event.key)) {
      event.preventDefault()
      show()
    }
    return
  }
  if (event.key === 'ArrowDown') { event.preventDefault(); move(1) }
  else if (event.key === 'ArrowUp') { event.preventDefault(); move(-1) }
  // 搜索框里 Home 和 End 留给文字光标。普通下拉可以直接跳到首尾。
  else if (!props.filterable && ['Home', 'End'].includes(event.key)) {
    event.preventDefault()
    move(event.key === 'Home' ? 1 : -1, true)
  } else if (event.key === 'Enter') {
    event.preventDefault()
    const option = visible.value[activeIndex.value]
    if (option) pick(option)
  } else if (event.key === 'Escape') {
    event.preventDefault()
    event.stopPropagation()
    if (!event.repeat) hide(true)
  }
  else if (event.key === 'Tab') hide(true)
}

watch(visible, () => { if (open.value) resetActive() })
watch(() => props.disabled, disabled => { if (disabled) hide() })
</script>

<template>
  <button
    ref="trigger"
    type="button"
    :class="['input-shell', 'select-trigger', invalid && 'is-invalid', disabled && 'is-disabled']"
    :disabled="disabled"
    role="combobox"
    aria-haspopup="listbox"
    :aria-expanded="open"
    :aria-controls="open ? listId : undefined"
    :aria-activedescendant="activeId"
    @click="open ? hide() : show()"
    @keydown="onKey"
  >
    <Icon v-if="current?.icon" :name="current.icon" :size="15" />
    <span :class="['select-value', !current && 'is-placeholder']">{{ current ? current.label : placeholder }}</span>
    <span
      v-if="clearable && current && !disabled"
      class="input-clear"
      role="button"
      aria-label="清空"
      @click.stop="emit('update:modelValue', typeof modelValue === 'number' ? null : '')"
    ><Icon name="x" :size="14" /></span>
    <Icon v-else class="select-caret" name="chevronDown" :size="15" />
  </button>
  <Teleport to="body">
    <Transition :css="false" @enter="(el, done) => overlayEnter(el, done, 'pop')" @leave="(el, done) => overlayLeave(el, done, 'pop')">
      <div
        v-if="open"
        ref="menu"
        class="select-menu m-float"
        @keydown="onKey"
      >
        <div v-if="filterable" class="select-search">
          <span class="input-shell">
            <Icon name="search" :size="14" />
            <input ref="searchInput" v-model="keyword" placeholder="搜索" aria-label="搜索选项"
              role="combobox" aria-expanded="true" :aria-controls="listId" :aria-activedescendant="activeId" />
          </span>
        </div>
        <div :id="listId" class="select-options" role="listbox">
          <div
            v-for="(o, i) in visible"
            :key="String(o.value)"
            :id="listId + '-' + i"
            role="option"
            :aria-selected="o.value === modelValue"
            :aria-disabled="o.disabled || undefined"
            :class="['select-option', i === activeIndex && 'is-active', o.value === modelValue && 'is-selected', o.disabled && 'is-disabled']"
            :style="o.depth ? { paddingLeft: `${10 + o.depth * 16}px` } : undefined"
            @pointerenter="!o.disabled && (activeIndex = i)"
            @click="pick(o)"
          >
            <Icon v-if="o.icon" :name="o.icon" :size="15" style="color: var(--ink-soft)" />
            <span class="opt-label">{{ o.label }}</span>
            <span v-if="o.hint" class="faint" style="font-size: 11px">{{ o.hint }}</span>
            <Icon v-if="o.value === modelValue" name="check" :size="14" />
          </div>
          <div v-if="!visible.length" class="select-empty">{{ emptyText }}</div>
        </div>
      </div>
    </Transition>
  </Teleport>
</template>
