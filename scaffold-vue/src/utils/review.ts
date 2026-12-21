// 只比较页面明确列出的字段。密码、验证码等凭据不要传入，敏感参数只留下“已修改”。
type Value = string | number | boolean | null | undefined
export interface Change { label: string; before: string; after: string }
export function changesOf(fields: Array<[label: string, before: Value, after: Value, sensitive?: boolean]>): Change[] {
  const show = (v: Value) => v == null || v === '' ? '（空）' : String(v)
  return fields.flatMap(([label, before, after, sensitive]) => {
    if (String(before ?? '') === String(after ?? '')) return []
    return [{ label, before: sensitive ? '已隐藏' : show(before), after: sensitive ? '已修改' : show(after) }]
  })
}

// 只列出增减的菜单和按钮。名字相同时保留父级路径，避免把不同菜单下的“编辑”混在一起。
interface MenuNode { id: number; name: string; children?: MenuNode[] }
export function permissionChanges(tree: MenuNode[], before: number[], after: number[], prefix = '') {
  const names = new Map<number, string>()
  function visit(nodes: MenuNode[], parent: string) {
    for (const node of nodes) {
      const path = parent + node.name
      names.set(node.id, path)
      if (node.children) visit(node.children, path + ' / ')
    }
  }
  visit(tree, '')
  const from = new Set(before)
  const to = new Set(after)
  const changes: Change[] = []
  for (const id of new Set([...from, ...to])) {
    if (from.has(id) === to.has(id)) continue
    changes.push({
      label: prefix + (names.get(id) ?? '权限编号 ' + id),
      before: from.has(id) ? '允许' : '未授权', after: to.has(id) ? '允许' : '未授权',
    })
  }
  return changes
}

// 批量操作固定对象和顺序。受保护账号不参与提交，失效的选中项也不能继续操作。
export function reviewSelection<Row extends { id: number; protectedAccount?: number }>(
  ids: (string | number)[], rows: Row[],
) {
  const index = new Map(rows.map(row => [row.id, row]))
  const chosen = [...new Set(ids.map(Number))].map(id => index.get(id))
  const targets = chosen.filter((row): row is Row => !!row && !row.protectedAccount)
  return { targets, skipped: chosen.length - targets.length }
}
