<script setup lang="ts">
import { computed } from 'vue'
import { lengthOf, passwordStrength } from '@/utils/credentials'

const props = defineProps<{ value: string }>()
// 不收集或上传密码。四段均由同一个分值决定，最高档四段全部点亮。
const strength = computed(() => passwordStrength(props.value))
</script>

<template>
  <!-- 密码强度开始，空值也占位，防止输入时表单上下跳 -->
  <span class="password-strength" :data-score="strength.score">
    <span>密码强度</span>
    <span class="strength-track" role="meter" aria-label="密码强度" :aria-valuenow="strength.percent" :aria-valuetext="strength.label" aria-valuemin="0" aria-valuemax="100">
      <i v-for="n in 4" :key="n" :class="{ 'is-on': n <= strength.score }" />
    </span>
    <b>{{ strength.label }}</b>
    <span class="tnum">{{ lengthOf(value) }}/16</span>
    <!-- 只读出等级和建议，避免每次按键重复朗读长度，也不回显密码。 -->
    <span class="strength-message" role="status"><span class="sr-only">{{ strength.label }}，</span>{{ strength.message }}</span>
  </span>
  <!-- 密码强度结束 -->
</template>
