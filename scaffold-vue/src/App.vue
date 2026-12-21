<script setup lang="ts">
import ToastHost from '@/components/ui/ToastHost.vue'
import ConfirmHost from '@/components/ui/ConfirmHost.vue'
import HintHost from '@/components/ui/HintHost.vue'
import ProgressBar from '@/components/ui/ProgressBar.vue'
import { navigating } from '@/router'
</script>

<template>
  <!-- 全局导航等待开始，顶部细条不拦截点击，页面就绪后立即收起 -->
  <ProgressBar v-if="navigating" class="route-progress" label="正在打开页面" />
  <!-- 全局导航等待结束 -->
  <router-view />
  <ToastHost />
  <ConfirmHost />
  <HintHost />
  <div class="grain-layer" aria-hidden="true" />
</template>
