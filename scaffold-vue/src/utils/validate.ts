import { emailError, hiddenCharacter, lengthOf, mobileError } from './credentials.ts'

/* 表单校验：规则返回错误文案，返回空表示通过。 */
export type Rule = (value: unknown) => string | undefined

export type Rules<T> = Partial<Record<keyof T, Rule[]>>

const isEmpty = (value: unknown) => value === undefined || value === null || String(value).trim() === ''

export const required = (message: string): Rule => value => (isEmpty(value) ? message : undefined)

export const pattern = (regexp: RegExp, message: string): Rule =>
  value => (isEmpty(value) || regexp.test(String(value)) ? undefined : message)

export const maxLength = (max: number, message?: string): Rule =>
  value => (isEmpty(value) || lengthOf(String(value)) <= max ? undefined : message ?? `不能超过 ${max} 个字符`)

// 允许选填，不让单独的控制字符被 trim 当成“没填”。部门可以留座机，个人只留手机号。
const blankContact = (value: unknown) => isEmpty(value) && !hiddenCharacter.test(String(value))
export const phone: Rule = value => {
  if (!blankContact(value) && mobileError(String(value))) return '手机号格式不正确'
}
export const contactPhone: Rule = value => {
  if (!phone(value)) return
  const raw = String(value)
  if (hiddenCharacter.test(raw) || !/^(?:0\d{2,3}[ -]?)?[1-9]\d{6,7}(?:-\d{1,6})?$/.test(raw.trim())) return '请填写手机号或座机，如 010-12345678'
}
export const email: Rule = value => {
  if (!blankContact(value)) return emailError(String(value)) || undefined
}

// 内容字段保留正常标点、网址和表达式。多行备注还允许换行，不把账号限制套给普通文本。
export const textRule = (max: number, multiline = false): Rule => value => {
  const raw = String(value ?? '')
  if (lengthOf(raw) > max) return '不能超过 ' + max + ' 个字符'
  if (hiddenCharacter.test(multiline ? raw.replace(/[\r\n\t]/g, '') : raw)) return '请移除不可见的控制字符'
}
export const remark = textRule(200, true)
export const configValue: Rule = value => required('请输入参数值')(value) || textRule(500)(value)

// 名称可包含常用业务标点，例如“研发中心（华东）”和“C++ 工程师”，不能只填标点。
export const title: Rule = value => {
  const text = String(value ?? '')
  const error = textRule(100)(text)
  if (error) return error
  if (!isEmpty(value) && (!/[\p{L}\p{N}]/u.test(text) || !/^[\p{L}\p{M}\p{N} ()（）【】\[\]·&+._/、，,：:—-]+$/u.test(text))) return '名称请用文字、数字和常用分隔符'
}

// 编码按各自用途区分。配置项按点分段，组件路径不允许空段或上级目录。
export const lowerCode = pattern(/^[a-z][a-z0-9_]*$/, '小写字母开头，仅含小写字母、数字和下划线')
export const postCode = pattern(/^[A-Za-z][\w-]*$/, '字母开头，仅含字母、数字、下划线和短横线')
export const configKey = pattern(/^[A-Za-z][\w-]*(?:\.[\w-]+)*$/, '字母开头，用点分隔各段，不能有空段')
export const routePath = pattern(/^\/(?:[\w-]+(?:\/[\w-]+)*)?$/, '以 / 开头，每段可用字母、数字、下划线和短横线')
export const componentPath = pattern(/^[\w-]+(?:\/[\w-]+)*(?:\.vue)?$/, '请使用组件路径，如 system/user/index')
export const permission = pattern(/^[a-zA-Z][\w-]*(?::[\w-]+)+$/, '用英文冒号分隔，如 system:user:add')

// 保留原始输入再校验，避免浏览器把 1e3 转成 1000，或把错误的排序当成默认值。
export const sortOrder: Rule = value => {
  if (value == null || value === '') return
  if (!/^[0-9]+$/.test(String(value)) || Number(value) > 2147483647) return '排序须为 0 到 2147483647 的整数'
}

/** 返回 { 字段: 错误文案 }，空对象表示全部通过 */
export function validate<T extends object>(form: T, rules: Rules<T>) {
  const errors: Partial<Record<keyof T, string>> = {}
  for (const key of Object.keys(rules) as (keyof T)[]) {
    for (const rule of rules[key] ?? []) {
      const message = rule(form[key])
      if (message) {
        errors[key] = message
        break
      }
    }
  }
  return errors
}
