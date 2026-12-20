import { computed, ref, watch } from 'vue'
import { validate, type Rules } from '@/utils/validate'

// 弹窗共用一份规则。用户动过哪个字段，就显示哪个字段的提示。提交时再检查整张表。
export function useFormValidation<T extends object>(form: T, rules: () => Rules<T>) {
  const submitted = ref(false)
  const touched = ref(new Set<string>())

  // TextInput 在中文输入法选字后才更新数据。同步记下改动，打开另一条记录时可立即重置。
  for (const key of Object.keys(form) as (keyof T)[]) {
    watch(() => form[key], () => touched.value.add(String(key)), { flush: 'sync' })
  }
  const all = computed(() => validate(form, rules()))
  const errors = computed(() => {
    if (submitted.value) return all.value
    const visible = { ...all.value }
    for (const key of Object.keys(visible) as (keyof T)[]) {
      if (!touched.value.has(String(key))) delete visible[key]
    }
    return visible
  })

  // 打开弹窗时不提前报错。修改某一项只会消除该项已经解决的错误。
  function reset() {
    submitted.value = false
    touched.value.clear()
  }
  function check() {
    submitted.value = true
    return Object.keys(all.value).length === 0
  }
  return { errors, reset, check }
}
