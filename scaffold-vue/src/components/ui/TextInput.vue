<script setup lang="ts">
import { inject, nextTick, ref, watch } from 'vue'
import Icon from '@/components/Icon.vue'
import { vHint } from '@/directives/hint'

const props = withDefaults(defineProps<{
  modelValue?: string | number | null
  placeholder?: string
  type?: 'text' | 'password' | 'number' | 'email' | 'tel'
  icon?: string
  invalid?: boolean
  disabled?: boolean
  readonly?: boolean
  clearable?: boolean
  multiline?: boolean
  rows?: number
  maxlength?: number
  autocomplete?: string
  name?: string
  inputmode?: 'tel' | 'numeric' | 'email' | 'text'
}>(), {
  type: 'text',
  rows: 3,
})

const emit = defineEmits<{
  (e: 'update:modelValue', value: string | number | null): void
  (e: 'enter'): void
}>()

const el = ref<HTMLInputElement | HTMLTextAreaElement | null>(null)

// 独立搜索框也会用这个组件。只有包在 Field 里的输入框才会提供标题和错误描述。
const field = inject<{ label: () => string | undefined; description: () => string | undefined; required: () => boolean | undefined } | undefined>('fieldInfo', undefined)
const revealed = ref(false)
const composing = ref(false)
watch(() => props.modelValue, value => { if (!value) revealed.value = false })

// 切换显示时保留选区，方便只改输错的几位。
async function toggleVisible() {
  const input = el.value
  if (!input) return
  const { selectionStart, selectionEnd } = input
  revealed.value = !revealed.value
  await nextTick()
  input.focus({ preventScroll: true })
  input.setSelectionRange(selectionStart, selectionEnd)
}

// 输入法组词期间不校验拼音，选字后再更新外层表单。
function onInput(event: Event) {
  if (composing.value || (event as InputEvent).isComposing) return
  const raw = (event.target as HTMLInputElement).value
  if (props.type !== 'number' && raw === props.modelValue) return
  if (props.type === 'number') emit('update:modelValue', raw === '' ? null : Number(raw))
  else emit('update:modelValue', raw)
}

function clear() {
  emit('update:modelValue', props.type === 'number' ? null : '')
  el.value?.focus()
}

defineExpose({ focus: () => el.value?.focus() })
</script>

<template>
  <span :class="['input-shell', invalid && 'is-invalid', disabled && 'is-disabled', multiline && 'is-multiline']">
    <Icon v-if="icon" :name="icon" :size="15" />
    <!-- 输入区域开始 -->
    <textarea
      v-if="multiline"
      ref="el"
      :value="modelValue ?? ''"
      :placeholder="placeholder"
      :disabled="disabled"
      :readonly="readonly"
      :rows="rows"
      :maxlength="maxlength"
      :aria-invalid="invalid || undefined"
      :aria-labelledby="field?.label()"
      :aria-describedby="field?.description()"
      :aria-required="field?.required()"
      @compositionstart="composing = true"
      @compositionend="composing = false; onInput($event)"
      @input="onInput"
    />
    <input
      v-else
      ref="el"
      :type="type === 'password' && revealed ? 'text' : type"
      :name="name"
      :inputmode="inputmode"
      :spellcheck="type === 'password' ? false : undefined"
      :value="modelValue ?? ''"
      :placeholder="placeholder"
      :disabled="disabled"
      :readonly="readonly"
      :maxlength="maxlength"
      :autocomplete="autocomplete"
      :aria-invalid="invalid || undefined"
      :aria-labelledby="field?.label()"
      :aria-describedby="field?.description()"
      :aria-required="field?.required()"
      @compositionstart="composing = true"
      @compositionend="composing = false; onInput($event)"
      @input="onInput"
      @keydown.enter="!$event.isComposing && !composing && emit('enter')"
    />
    <!-- 输入区域结束 -->
    <!-- 密码显隐和清空开始，按钮不触发表单提交 -->
    <button v-if="type === 'password' && !multiline" class="input-clear input-eye" type="button"
      v-hint.action="revealed ? '隐藏密码' : '显示密码'"
      :disabled="disabled" :aria-label="revealed ? '隐藏密码' : '显示密码'" :aria-pressed="revealed"
      @mousedown.prevent @click.prevent="toggleVisible">
      <Icon :name="revealed ? 'eyeOff' : 'eye'" :size="17" />
    </button>
    <button
      v-if="clearable && !readonly && modelValue !== '' && modelValue !== null && modelValue !== undefined && !disabled"
      type="button"
      class="input-clear"
      v-hint.action="'清空'"
      aria-label="清空"
      @click="clear"
    >
      <Icon name="x" :size="14" />
    </button>
    <!-- 密码显隐和清空结束 -->
  </span>
</template>
