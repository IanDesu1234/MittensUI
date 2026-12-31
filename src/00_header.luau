--!nonstrict
--[[
    MittensUI / OllieUI — Oasis-inspired Modular UI Library (v3)
    Single-file Luau for Roblox client executors and Roblox Studio.
    Built from the src/ fragments — edit those, never this generated file.

    Public surface (Rayfield-compatible, unchanged):
      Library:CreateWindow(options)        -> Window
      Window:CreateTab(name, icon)         -> Tab
      Tab:Create<Element>(options)         -> Element      (legacy: auto card)
      Library:Notify(options)              -> Notification
      Library:ChangeTheme(name|table)      -> boolean
      Library:SaveConfiguration()          -> boolean
      Library:LoadConfiguration()          -> boolean
      Library:Destroy()
      Library.Flags[flag]
      Library.Themes.Default / .Slate / .Light / .Amethyst / .Ember / .Emerald
        / .Crimson / .Nord / .Mocha / .Sunset / .Cream

    New modular surface (OasisUI-inspired architecture):
      Tab:CreateSubTab(name, icon)         -> SubTab (own card grid + pill strip)
      Tab:SelectSubTab(subOrName, silent?) -> show a sub-tab by handle/name/index
      Tab:CreateCard(title, opts)          -> ModuleCard (also SubTab:CreateCard)
      Tab:SetDefaultSubTabTitle(title)     -> names the tab-level card grid
      ModuleCard:Create<Element>(options)  -> Element      (same builders as Tab)
      ModuleCard:SetTitle / SetCollapsed / SetFavorite / SetSourceCaption / PopOut / Dock / Destroy
      Tab:Destroy / SubTab:Destroy         -> unregister from window, sidebar, search
      Window:SelectTab / SelectFavorites / SelectSettings / SetSearch / Resize
      Window.Config                        -> ConfigManager (named profiles)
      Window.ThemeEditor                   -> live theme editor state
      Element:GetValue / SetValue / SetVisible / SetDisabled / SetDescription
              / OnChanged / Destroy        -> uniform element surface (Stage 3)
      Window:SetLoadingStatus(status, opts) / SetLoadingProgress(0..1 | nil)
      Window:GetLoadingState() / GetAccessState() / CompleteLoading()
      Window:FailLoading(message, opts) / RetryLoading()
      Window options: LoadingTitle, LoadingSubtitle, AccessConfig = { Enabled = false, Provider = nil }
        (access verification is opt-in and disabled by default; no backend ships here)

    Architecture:
      ModuleCard      self-contained card: header (title, collapse, star, pop-out)
                      + body of element cards; draggable by header.
      ColumnLayout    responsive 2-column masonry per page (1 column below
                      300 px page width); card heights are measured from live
                      body size; drag/drop reorders with a hairline drop
                      indicator and tweened snap.
      SubTab          named pill-strip page inside a Tab, each with its own grid.
      Favorites       sidebar view that adopts every starred card (live controls).
      FloatingPanel   draggable HUD panel on the shared GUI layer that holds a
                      detached ModuleCard; stays visible while the main window
                      is hidden or minimized; dock button returns it home.
      ThemeEditor     live accent/background/surface/border/text pickers,
                      background transparency + corner radius sliders, presets.
      ConfigManager   schema-3 Config.json profiles: flags, favorites, layout
                      (column assignment + card order), collapsed state, theme
                      customization, floating panel positions, active views.

    Code standards: Maid-tracked teardown, task.* scheduling, guarded executor
    globals (type(...) == "function"), type annotations on public functions,
    TweenService motion (Quint/Quart Out, 0.14–0.22 s).
]]
