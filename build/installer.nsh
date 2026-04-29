; ===========================================================
; Vibo NSIS 自定义脚本 — 文案 / 字体 / 微调
; 由 electron-builder 通过 nsis.include 引入
; ===========================================================

; --- 自定义欢迎页 / 完成页文案（中文 / English）---
!macro customHeader
  ; 安装器窗口标题
  !define MUI_WELCOMEPAGE_TITLE_3LINES
  !define MUI_FINISHPAGE_TITLE_3LINES
!macroend

!macro customWelcomePage
  ; 留空 — electron-builder 已经处理 welcome 页
!macroend

; --- 简化卸载文案 ---
!macro customUnInit
!macroend

; --- 安装结束后弹出完成页（电子产品标准做法）---
!macro customInstall
!macroend

; --- Finish 页：勾选 "Launch Vibo" 时的复选框样式由 electron-builder 自动处理 ---
