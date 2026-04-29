import type { ReactElement } from 'react';
import { useEffect, useRef, useState } from 'react';

import type { WindowContext } from '@shared/contracts/window';

interface TopMenuLabel {
  index: number;
  label: string;
}

interface WindowTitleBarProps {
  context: WindowContext;
  title?: string;
}

/**
 * Windows-only 自绘标题栏。
 *
 * - 启动器/项目窗口：显示 File / Edit / View / Window 等顶层菜单按钮；
 *   点击后通过 IPC 让主进程使用原生 Menu.popup() 弹出子菜单（外观仍为系统原生）。
 * - 设置窗口：仅显示一个空的可拖拽条，以匹配 titleBarOverlay 高度，且不显示任何菜单。
 *
 * macOS / Linux 下不渲染（返回 null）。窗口控制按钮由 Electron 的
 * titleBarOverlay 自动绘制于右上角，因此本组件只需占位 36px 高度。
 */
export function WindowTitleBar({ context, title }: WindowTitleBarProps): ReactElement | null {
  const [isWindows, setIsWindows] = useState(false);
  const [topMenus, setTopMenus] = useState<TopMenuLabel[]>([]);
  const containerRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    let cancelled = false;

    void window.viboApp
      .getPlatform()
      .then((platform) => {
        if (!cancelled) {
          setIsWindows(platform === 'win32');
          if (typeof document !== 'undefined') {
            document.documentElement.dataset.platform = platform;
          }
        }
      })
      .catch(() => {
        // 静默：非 Windows 平台返回 null 即可。
      });

    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    if (!isWindows || context.kind === 'settings') {
      return;
    }

    let cancelled = false;

    void window.viboApp
      .getTopMenus()
      .then((labels) => {
        if (!cancelled) {
          setTopMenus(labels);
        }
      })
      .catch(() => {
        // 忽略
      });

    const unsubscribe = window.viboApp.onMenuUpdated((labels) => {
      setTopMenus(labels);
    });

    return () => {
      cancelled = true;
      unsubscribe();
    };
  }, [isWindows, context.kind]);

  if (!isWindows) {
    return null;
  }

  const showMenuItems = context.kind !== 'settings';

  function handleMenuClick(event: React.MouseEvent<HTMLButtonElement>, index: number): void {
    event.preventDefault();
    event.stopPropagation();
    const rect = (event.currentTarget as HTMLElement).getBoundingClientRect();
    void window.viboApp.popupTopMenu({
      index,
      x: rect.left,
      y: rect.bottom,
    });
  }

  return (
    <div className="window-titlebar" data-window-kind={context.kind} ref={containerRef}>
      {showMenuItems ? (
        <div className="window-titlebar-menu">
          {topMenus.map((item) =>
            item.label ? (
              <button
                key={item.index}
                type="button"
                className="window-titlebar-menu-item"
                onClick={(event) => handleMenuClick(event, item.index)}
              >
                {item.label}
              </button>
            ) : null,
          )}
        </div>
      ) : null}
      {title ? <div className="window-titlebar-title">{title}</div> : null}
      <div className="window-titlebar-drag" />
    </div>
  );
}
