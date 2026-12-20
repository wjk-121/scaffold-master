import test from 'node:test'
import assert from 'node:assert/strict'
import { email, maxLength, phone, required, validate, componentPath, configKey, configValue, contactPhone, lowerCode, permission, postCode, remark, routePath, sortOrder, title, textRule } from '../validate.ts'

test('validate returns the first failing message per field', () => {
  const errors = validate(
    { name: '', phone: 'abc', email: 'a@example.com', code: 'x'.repeat(5) },
    {
      name: [required('请输入名称')],
      phone: [phone],
      email: [email],
      code: [required('请输入编码'), maxLength(4)],
    },
  )
  assert.deepEqual(errors, { name: '请输入名称', phone: '手机号格式不正确', code: '不能超过 4 个字符' })
})

test('optional format rules skip empty values', () => {
  assert.deepEqual(validate({ phone: '', email: '  ' }, { phone: [phone], email: [email] }), {})
})

test('姓名以外的业务名称、内容和多行备注按用途保留标点', () => {
  for (const value of ['研发中心（华东）', 'C++ 工程师', 'R&D-01']) assert.equal(title(value), undefined)
  for (const value of ['研发<>', '---', '资料\u0000', '部'.repeat(101)]) assert.ok(title(value))
  assert.equal(configValue('{"url":"https://example.com/?a=1&b=2"}'), undefined)
  assert.equal(remark('一行\n二行\t#文本！'), undefined)
  assert.ok(remark('a'.repeat(201)))
  assert.ok(configValue('a'.repeat(501)))
  assert.ok(textRule(100)('a\u200Bb'))
  assert.equal(textRule(100)('😊'.repeat(100)), undefined)
})

test('部门分机和个人手机不能混用，排序仅接受范围内的完整整数', () => {
  assert.equal(contactPhone('010-12345678-101'), undefined)
  assert.ok(phone('010-12345678-101'))
  for (const raw of ['-------', '010-a1234567', '138--0013-8000']) assert.ok(contactPhone(raw))
  for (const raw of [0, '10', '', null, 2147483647]) assert.equal(sortOrder(raw), undefined)
  for (const raw of ['1e3', '-1', '1.5', 2147483648, '  ', '３']) assert.ok(sortOrder(raw))
})

test('编码、路由、组件和权限标识使用各自的分隔符', () => {
  assert.equal(lowerCode('sys_admin'), undefined)
  assert.ok(lowerCode('Sys-Admin'))
  assert.equal(postCode('QA-1'), undefined)
  assert.ok(postCode('QA#'))
  assert.equal(configKey('sys.login-mode'), undefined)
  assert.ok(configKey('sys..theme'))
  assert.equal(componentPath('system/user/index'), undefined)
  assert.ok(componentPath('../file'))
  assert.equal(routePath('/system/user'), undefined)
  assert.ok(routePath('/system//index'))
  assert.equal(permission('system:user:edit'), undefined)
  assert.ok(permission('system::edit'))
})
