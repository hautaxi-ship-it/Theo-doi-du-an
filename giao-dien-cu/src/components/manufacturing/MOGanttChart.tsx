'use client';

import React, { useMemo, useState } from 'react';
import { Gantt, Task, ViewMode } from 'gantt-task-react';
import 'gantt-task-react/dist/index.css';
import { ManufacturingOrder, MO_DETAIL_PHASE_META } from '@/types';
import { getMOProgressSnapshot, getProgressWarningMeta } from '@/lib/mo-utils';
import { formatDateVN, cn } from '@/lib/utils';
import { CalendarRange, ChevronDown, ChevronRight, ZoomIn } from 'lucide-react';

interface MOGanttChartProps {
  mos: ManufacturingOrder[];
  onSelectMO: (moId: string) => void;
}

interface GanttTaskMeta {
  mo: ManufacturingOrder;
  phaseKind: 'PROJECT' | 'PREP' | 'MATERIAL' | 'PRODUCTION';
  overallProgress: number;
}

function parseSafeDate(dateStr?: string, fallback?: Date): Date {
  if (dateStr) {
    const parsed = new Date(dateStr);
    if (!Number.isNaN(parsed.getTime())) {
      return parsed;
    }
  }
  return fallback ? new Date(fallback.getTime()) : new Date();
}

export const MOGanttChart: React.FC<MOGanttChartProps> = ({ mos, onSelectMO }) => {
  const [viewMode, setViewMode] = useState<ViewMode>(ViewMode.Week);
  const [collapsedMap, setCollapsedMap] = useState<Record<string, boolean>>({});
  const [selectedTaskId, setSelectedTaskId] = useState<string>('');

  const { tasks, metaByTaskId } = useMemo(() => {
    const list: Task[] = [];
    const metaMap = new Map<string, GanttTaskMeta>();

    mos.forEach((mo, idx) => {
      const snapshot = getMOProgressSnapshot(mo);
      const warn = getProgressWarningMeta(snapshot.overallProgress);

      const start = parseSafeDate(mo.startDate || mo.createdAt);
      const rawEnd = parseSafeDate(
        mo.targetEndDate,
        new Date(start.getTime() + 21 * 24 * 60 * 60 * 1000)
      );

      const minDurationMs = 6 * 24 * 60 * 60 * 1000;
      const end =
        rawEnd.getTime() - start.getTime() < minDurationMs
          ? new Date(start.getTime() + minDurationMs)
          : rawEnd;

      const totalMs = end.getTime() - start.getTime();
      const dayMs = 24 * 60 * 60 * 1000;

      const p1Duration = Math.max(dayMs, Math.round(totalMs * 0.25));
      const p2Duration = Math.max(dayMs, Math.round(totalMs * 0.25));

      const p1End = new Date(Math.min(end.getTime() - 2 * dayMs, start.getTime() + p1Duration));
      const p2End = new Date(Math.min(end.getTime() - dayMs, p1End.getTime() + p2Duration));

      const isCollapsed = Boolean(collapsedMap[mo.id]);

      // 1. Thanh tổng thể của LSX (Project row)
      list.push({
        id: mo.id,
        type: 'project',
        name: `${mo.moCode} (${mo.factory})`,
        start,
        end,
        progress: Math.round(snapshot.overallProgress),
        hideChildren: isCollapsed,
        displayOrder: idx * 4 + 1,
        styles: {
          backgroundColor: warn.hexBg,
          backgroundSelectedColor: warn.hexBg,
          progressColor: warn.hexProgress,
          progressSelectedColor: warn.hexProgress,
        },
      });
      metaMap.set(mo.id, {
        mo,
        phaseKind: 'PROJECT',
        overallProgress: snapshot.overallProgress,
      });

      // 2. Giai đoạn 1: Chuẩn bị (Hồ sơ SX + Phản hồi VT)
      const prepId = `${mo.id}__prep`;
      list.push({
        id: prepId,
        type: 'task',
        project: mo.id,
        name: '1. Chuẩn bị (HS + VT)',
        start,
        end: p1End,
        progress: snapshot.preparationPercent,
        displayOrder: idx * 4 + 2,
        styles: {
          backgroundColor: '#dbeafe',
          backgroundSelectedColor: '#bfdbfe',
          progressColor: '#2563eb',
          progressSelectedColor: '#1d4ed8',
        },
      });
      metaMap.set(prepId, {
        mo,
        phaseKind: 'PREP',
        overallProgress: snapshot.overallProgress,
      });

      // 3. Giai đoạn 2: Vật tư về
      const matId = `${mo.id}__mat`;
      list.push({
        id: matId,
        type: 'task',
        project: mo.id,
        dependencies: [prepId],
        name: '2. Vật tư về kho',
        start: p1End,
        end: p2End,
        progress: snapshot.executionProgress.materialArrivalProgress,
        displayOrder: idx * 4 + 3,
        styles: {
          backgroundColor: '#fef3c7',
          backgroundSelectedColor: '#fde68a',
          progressColor: '#d97706',
          progressSelectedColor: '#b45309',
        },
      });
      metaMap.set(matId, {
        mo,
        phaseKind: 'MATERIAL',
        overallProgress: snapshot.overallProgress,
      });

      // 4. Giai đoạn 3: Sản xuất (Triển khai & Gia công)
      const prodId = `${mo.id}__prod`;
      list.push({
        id: prodId,
        type: 'task',
        project: mo.id,
        dependencies: [matId],
        name: '3. Sản xuất & KCS',
        start: p2End,
        end,
        progress: snapshot.executionProgress.productionProgress,
        displayOrder: idx * 4 + 4,
        styles: {
          backgroundColor: '#d1fae5',
          backgroundSelectedColor: '#a7f3d0',
          progressColor: '#059669',
          progressSelectedColor: '#047857',
        },
      });
      metaMap.set(prodId, {
        mo,
        phaseKind: 'PRODUCTION',
        overallProgress: snapshot.overallProgress,
      });
    });

    return { tasks: list, metaByTaskId: metaMap };
  }, [mos, collapsedMap]);

  const handleToggleExpander = (task: Task) => {
    setCollapsedMap((prev) => ({
      ...prev,
      [task.id]: !prev[task.id],
    }));
  };

  const handleToggleAll = (collapse: boolean) => {
    const next: Record<string, boolean> = {};
    mos.forEach((m) => {
      next[m.id] = collapse;
    });
    setCollapsedMap(next);
  };

  const allCollapsed = mos.length > 0 && mos.every((m) => collapsedMap[m.id]);

  return (
    <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
      {/* Toolbar & Legends */}
      <div className="p-4 border-b border-slate-200 flex flex-col lg:flex-row lg:items-center justify-between gap-3 bg-slate-50/70">
        <div>
          <h2 className="text-sm font-bold text-slate-900 flex items-center gap-2">
            <CalendarRange className="w-4 h-4 text-blue-600" />
            <span>Biểu Đồ Gantt Tiến Độ Lệnh Sản Xuất ({mos.length} LSX)</span>
          </h2>
          <p className="text-[11px] text-slate-500 mt-0.5">
            Mỗi LSX hiển thị tổng thể (theo màu cảnh báo) và 3 giai đoạn: Chuẩn bị ➔ Vật tư ➔ Sản xuất • Bấm vào thanh để xem chi tiết
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={() => handleToggleAll(!allCollapsed)}
            className="px-2.5 py-1.5 rounded-lg border border-slate-200 bg-white hover:bg-slate-100 text-xs font-semibold text-slate-700 transition"
          >
            {allCollapsed ? 'Mở rộng giai đoạn' : 'Thu gọn giai đoạn'}
          </button>

          <div className="inline-flex items-center bg-white border border-slate-200 rounded-lg p-0.5">
            <span className="px-2 text-[11px] font-semibold text-slate-400 flex items-center gap-1">
              <ZoomIn className="w-3 h-3" />
              Zoom:
            </span>
            <button
              type="button"
              onClick={() => setViewMode(ViewMode.Week)}
              className={cn(
                'px-3 py-1 rounded-md text-xs font-bold transition',
                viewMode === ViewMode.Week
                  ? 'bg-slate-900 text-white'
                  : 'text-slate-600 hover:bg-slate-100'
              )}
            >
              Theo Tuần
            </button>
            <button
              type="button"
              onClick={() => setViewMode(ViewMode.Month)}
              className={cn(
                'px-3 py-1 rounded-md text-xs font-bold transition',
                viewMode === ViewMode.Month
                  ? 'bg-slate-900 text-white'
                  : 'text-slate-600 hover:bg-slate-100'
              )}
            >
              Theo Tháng
            </button>
          </div>
        </div>
      </div>

      {/* Phase & Warning Legend */}
      <div className="px-4 py-2.5 border-b border-slate-100 flex flex-wrap items-center gap-4 text-[11px] text-slate-600 bg-white">
        <span className="font-bold text-slate-700">Giai đoạn:</span>
        <span className="inline-flex items-center gap-1.5">
          <span className="w-3 h-3 rounded-xs bg-blue-600 inline-block" />
          Chuẩn bị (HS + Phản hồi VT)
        </span>
        <span className="inline-flex items-center gap-1.5">
          <span className="w-3 h-3 rounded-xs bg-amber-600 inline-block" />
          Vật tư về
        </span>
        <span className="inline-flex items-center gap-1.5">
          <span className="w-3 h-3 rounded-xs bg-emerald-600 inline-block" />
          Sản xuất &amp; KCS
        </span>
        <span className="text-slate-300">|</span>
        <span className="font-bold text-slate-700">Cảnh báo LSX:</span>
        <span className="inline-flex items-center gap-1 font-semibold text-rose-700">
          <span className="w-2.5 h-2.5 rounded-full bg-rose-500 inline-block" /> &lt; 50%
        </span>
        <span className="inline-flex items-center gap-1 font-semibold text-amber-700">
          <span className="w-2.5 h-2.5 rounded-full bg-amber-500 inline-block" /> 50% - 80%
        </span>
        <span className="inline-flex items-center gap-1 font-semibold text-emerald-700">
          <span className="w-2.5 h-2.5 rounded-full bg-emerald-500 inline-block" /> &gt; 80%
        </span>
      </div>

      {tasks.length === 0 ? (
        <div className="p-10 text-center text-xs text-slate-400">
          Không có Lệnh sản xuất nào phù hợp bộ lọc để hiển thị trên biểu đồ Gantt.
        </div>
      ) : (
        <div className="overflow-x-auto">
          <Gantt
            tasks={tasks}
            viewMode={viewMode}
            locale="vi"
            listCellWidth="340px"
            columnWidth={viewMode === ViewMode.Month ? 160 : 90}
            rowHeight={42}
            headerHeight={50}
            barCornerRadius={6}
            todayColor="rgba(59, 130, 246, 0.12)"
            onClick={(task) => {
              const targetMoId = task.project || task.id;
              onSelectMO(targetMoId);
            }}
            onSelect={(task, isSelected) => {
              setSelectedTaskId(isSelected ? task.id : '');
            }}
            onExpanderClick={handleToggleExpander}
            TaskListHeader={({ headerHeight, rowWidth }) => (
              <div
                style={{ height: headerHeight, width: rowWidth }}
                className="flex items-center border-b border-r border-slate-200 bg-slate-100/90 text-[11px] font-bold text-slate-700 uppercase tracking-wider shrink-0"
              >
                <div className="flex-1 px-3 truncate">Lệnh SX / Giai đoạn</div>
                <div className="w-20 px-2 text-center border-l border-slate-200">Bắt đầu</div>
                <div className="w-20 px-2 text-center border-l border-slate-200">Hạn HT</div>
              </div>
            )}
            TaskListTable={({ rowHeight, rowWidth, tasks: tableTasks, onExpanderClick }) => (
              <div style={{ width: rowWidth }} className="border-r border-slate-200 text-xs">
                {tableTasks.map((t) => {
                  const isProject = t.type === 'project';
                  const meta = metaByTaskId.get(t.id);
                  const targetMoId = t.project || t.id;

                  return (
                    <div
                      key={t.id}
                      style={{ height: rowHeight }}
                      className={cn(
                        'flex items-center border-b border-slate-100 transition',
                        isProject ? 'bg-slate-50/90 font-bold text-slate-900' : 'bg-white text-slate-600',
                        selectedTaskId === t.id && 'bg-blue-50/70'
                      )}
                    >
                      <div className="flex-1 px-2 flex items-center gap-1 min-w-0">
                        {isProject ? (
                          <button
                            type="button"
                            onClick={() => onExpanderClick(t)}
                            className="p-0.5 rounded hover:bg-slate-200 text-slate-600 shrink-0"
                            title="Mở rộng / thu gọn giai đoạn"
                          >
                            {t.hideChildren ? (
                              <ChevronRight className="w-3.5 h-3.5" />
                            ) : (
                              <ChevronDown className="w-3.5 h-3.5" />
                            )}
                          </button>
                        ) : (
                          <span className="w-4 shrink-0" />
                        )}
                        <button
                          type="button"
                          onClick={() => onSelectMO(targetMoId)}
                          className={cn(
                            'truncate text-left hover:underline',
                            isProject ? 'font-mono text-[11px] text-amber-900' : 'text-[11px] pl-1'
                          )}
                          title={meta ? `${meta.mo.moCode} - ${meta.mo.productPartName}` : t.name}
                        >
                          {t.name}
                        </button>
                      </div>
                      <div className="w-20 px-1.5 text-center text-[10px] text-slate-500 border-l border-slate-100 shrink-0">
                        {formatDateVN(t.start.toISOString().split('T')[0])}
                      </div>
                      <div className="w-20 px-1.5 text-center text-[10px] text-slate-700 font-semibold border-l border-slate-100 shrink-0">
                        {formatDateVN(t.end.toISOString().split('T')[0])}
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
            TooltipContent={({ task }) => {
              const meta = metaByTaskId.get(task.id);
              if (!meta) return null;
              const { mo, overallProgress } = meta;
              const snap = getMOProgressSnapshot(mo);
              const phaseMeta = MO_DETAIL_PHASE_META[snap.phaseStatus];
              const warn = getProgressWarningMeta(overallProgress);

              return (
                <div className="bg-slate-900 text-white p-3 rounded-xl shadow-xl border border-slate-700 text-xs max-w-xs space-y-1.5">
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-mono font-black text-amber-400">{mo.moCode}</span>
                    <span className={cn('text-[10px] px-2 py-0.5 rounded-full font-bold border', warn.badgeClass)}>
                      {overallProgress}%
                    </span>
                  </div>
                  <div className="font-semibold text-slate-100 line-clamp-2">{mo.productPartName}</div>
                  <div className="text-[11px] text-slate-300">
                    PO: <b>{mo.orderCode}</b> • Nhà máy: <b>{mo.factory}</b>
                  </div>
                  <div className="text-[11px] text-slate-300">
                    Thời gian: {formatDateVN(mo.startDate)} ➔ {formatDateVN(mo.targetEndDate)}
                  </div>
                  <div className="grid grid-cols-3 gap-1.5 pt-1 border-t border-slate-700 text-[10px]">
                    <div>
                      <span className="text-slate-400 block">Chuẩn bị</span>
                      <b className="text-sky-300">{snap.preparationPercent}%</b>
                    </div>
                    <div>
                      <span className="text-slate-400 block">Vật tư về</span>
                      <b className="text-amber-300">{snap.executionProgress.materialArrivalProgress}%</b>
                    </div>
                    <div>
                      <span className="text-slate-400 block">Sản xuất</span>
                      <b className="text-emerald-300">{snap.executionProgress.productionProgress}%</b>
                    </div>
                  </div>
                  <div className="text-[10px] text-slate-400 pt-1 flex items-center justify-between">
                    <span>{phaseMeta.label}</span>
                    <span className="text-amber-300 font-semibold">Bấm để mở chi tiết →</span>
                  </div>
                </div>
              );
            }}
          />
        </div>
      )}
    </div>
  );
};
