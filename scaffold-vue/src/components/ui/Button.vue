<script setup lang="ts">
import Icon from '@/components/Icon.vue'

withDefaults(defineProps<{
  variant?: 'primary' | 'secondary' | 'ghost' | 'text' | 'danger'
  size?: 'md' | 'sm'
  icon?: string
  loading?: boolean
  /** 操作有明确名称时，等待期间用动词替换原文字，老页面未传时仍保留插槽。 */
  loadingText?: string
  disabled?: boolean
  danger?: boolean
  block?: boolean
  type?: 'button' | 'submit'
}>(), {
  variant: 'secondary',
  size: 'md',
  type: 'button',
})
</script>

<template>
  <button
    :type="type"
    :class="[
      'btn', `btn-${variant}`,
      size === 'sm' && 'btn-sm',
      block && 'btn-block',
      danger && 'is-danger',
      variant === 'secondary' && 'm-pill',
    ]"
    :disabled="disabled || loading"
    :aria-busy="loading || undefined"
  >
    <span v-if="loading" class="spinner" aria-hidden="true" />
    <Icon v-else-if="icon" :name="icon" :size="size === 'sm' ? 14 : 16" />
    <template v-if="loading && loadingText">{{ loadingText }}</template>
    <slot v-else />
  </button>
</template>
