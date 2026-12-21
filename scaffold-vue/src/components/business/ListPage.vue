<script setup lang="ts">
import { computed, ref, useSlots } from 'vue'
import PageHeader from '@/components/ui/PageHeader.vue'
import Panel from '@/components/ui/Panel.vue'
import DataTable, { type Column } from '@/components/ui/DataTable.vue'
import Pagination from '@/components/ui/Pagination.vue'
import IconButton from '@/components/ui/IconButton.vue'
import Button from '@/components/ui/Button.vue'
import TaskStatus from '@/components/ui/TaskStatus.vue'
import SearchForm from './SearchForm.vue'
import type { ListPageState } from '@/composables/list'
import type { TaskState } from '@/composables/task'
import { floatBarEnter, floatBarLeave } from '@/composables/motion'
import { useUndo } from '@/composables/toast'

/* ============================================================
   统一列表页：页面头 → 查询区 → 表格面板（刷新 / 导出 / 批量条）→ 分页。
   页面只提供：list（useListPage 返回值）、columns、查询字段与单元格插槽。
   单元格插槽 cell-<key> 原样转发给 DataTable。
   ============================================================ */
const props = withDefaults(defineProps<{
  title: string
  desc?: string
  list: ListPageState
  columns: Column[]
  tableTitle?: string
  selectable?: boolean
  rowKey?: string
  minWidth?: number
  /** 为 true 时用 #alt 插槽（画布、看板、矩阵等版式）替换查询区与表格 */
  altView?: boolean
  /** 共用表格数据的画布沿用列表状态。独立取数的看板传自己的任务，自管提示的视图传 false。 */
  altTask?: TaskState | false
}>(), {
  tableTitle: '数据列表',
  rowKey: 'id',
  altTask: undefined,
})

const slots = useSlots()
const viewTask = computed(() => props.altTask ?? props.list.task)
const isTree = 'tree' in props.list
const table = ref<{ expandAll: () => void; collapseAll: () => void } | null>(null)
const cellSlots = Object.keys(slots).filter(name => name.startsWith('cell-'))

// 仅撤销“取消选择”。换页、刷新、切换视图或重新勾选后，原先的选择不再适用。
const offerUndo = useUndo([() => props.list.selected.value, () => props.list.rows.value, () => props.altView, () => props.list.loading.value])
function clearSelection() {
  const previous = props.list.selected.value.slice()
  if (!previous.length) return
  props.list.selected.value = []
  offerUndo(`已取消选择 ${previous.length} 项`, () => { props.list.selected.value = previous })
}
</script>

<template>
  <div class="page">
    <PageHeader :title="title" :desc="desc">
      <template v-if="$slots.spec" #spec><slot name="spec" /></template>
      <slot name="actions" />
    </PageHeader>

    <!-- 页头下方的整宽内容（视图切换、概览横带等） -->
    <slot name="before" />

    <!-- 扩展视图开始，沿用原画布、矩阵和看板，失败只重试当前视图的数据 -->
    <div v-if="altView" class="alt-view reveal">
      <TaskStatus v-if="list.canExport" :task="list.download" label="导出文件" download />
      <TaskStatus v-if="viewTask" :task="viewTask" :label="title" />
      <slot v-if="!viewTask || !viewTask.error || viewTask.updatedAt" name="alt" />
    </div>
    <!-- 扩展视图结束 -->
    <div v-else :class="$slots.side ? 'split' : undefined">
      <aside v-if="$slots.side" class="split-side m-surface reveal"><slot name="side" /></aside>
      <div class="stack">
        <SearchForm v-if="$slots.search" :loading="list.loading.value" @search="list.search()" @reset="list.reset()">
          <slot name="search" :query="list.query" />
        </SearchForm>

        <Panel class="reveal" :title="tableTitle" :meta="list.task.updatedAt ? `共 ${list.total.value} 条` : undefined">
          <template #tools>
            <slot name="tools" />
            <template v-if="isTree">
              <IconButton name="chevronDown" label="全部展开" bordered @click="table?.expandAll()" />
              <IconButton name="chevronRight" label="全部收起" bordered @click="table?.collapseAll()" />
            </template>
            <IconButton name="refresh" label="刷新" bordered :loading="list.loading.value" @click="list.load()" />
            <IconButton v-if="list.canExport" name="download" label="导出当前查询结果" bordered :loading="list.exporting.value" @click="list.exportData()" />
          </template>
          <!-- 文件接收开始。导出和表格刷新分别展示，停止下载不会中断查询。 -->
          <TaskStatus v-if="list.canExport" :task="list.download" label="导出文件" download />
          <!-- 文件接收结束 -->

          <DataTable
            ref="table"
            v-model:selected="list.selected.value"
            :columns="columns"
            :data="list.rows.value"
            :loading="list.loading.value"
            :task="list.task"
            :empty-text="list.filtered.value ? '没有符合当前条件的数据，请调整条件或重置' : '暂无数据'"
            :selectable="selectable"
            :row-key="rowKey"
            :min-width="minWidth"
            :tree="isTree"
          >
            <template v-for="name in cellSlots" :key="name" #[name]="scope">
              <slot :name="name" v-bind="scope" />
            </template>
          </DataTable>

          <Pagination
            v-if="!isTree && list.task.updatedAt"
            :total="list.total.value"
            :page="list.page.value"
            :page-size="list.pageSize.value"
            @update:page="list.setPage($event)"
            @update:page-size="list.setPageSize($event)"
          />
        </Panel>
      </div>
    </div>

    <!-- 批量操作浮条：勾选后从底部升起（放 Discharge），#batch 插槽 API 不变 -->
    <Teleport to="body">
      <Transition :css="false" @enter="floatBarEnter" @leave="floatBarLeave">
        <div v-if="selectable && list.selected.value.length" class="float-bar" role="region" aria-label="批量操作">
          <span class="float-bar-count">已选 <b class="tnum">{{ list.selected.value.length }}</b> 项</span>
          <span class="float-bar-sep" aria-hidden="true" />
          <slot name="batch" :ids="list.selected.value" />
          <Button variant="text" size="sm" class="float-bar-clear" @click="clearSelection">取消选择</Button>
        </div>
      </Transition>
    </Teleport>

    <slot />
  </div>
</template>
