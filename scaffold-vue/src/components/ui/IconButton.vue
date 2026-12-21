<script setup lang="ts">
import Icon from '@/components/Icon.vue'
import { vHint } from '@/directives/hint'

withDefaults(defineProps<{
  name: string
  label: string
  size?: number
  bordered?: boolean
  danger?: boolean
  small?: boolean
  disabled?: boolean
  loading?: boolean
}>(), {
  size: 17,
})
</script>

<template>
  <button
    type="button"
    :class="['icon-btn', bordered && 'is-bordered', danger && 'is-danger', small && 'icon-btn-sm']"
    v-hint.action="label"
    :aria-label="label"
    :disabled="disabled || loading"
    :aria-busy="loading || undefined"
  >
    <span v-if="loading" class="spinner" aria-hidden="true" />
    <Icon v-else :name="name" :size="size" />
  </button>
</template>
