<script setup lang="ts">
import ToastHost from '@/components/ui/ToastHost.vue'
import ConfirmHost from '@/components/ui/ConfirmHost.vue'
import HintHost from '@/components/ui/HintHost.vue'
</script>

<template>
  <router-view />
  <ToastHost />
  <ConfirmHost />
  <HintHost />
  <div class="grain-layer" aria-hidden="true" />
</template>
