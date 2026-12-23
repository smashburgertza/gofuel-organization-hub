import { useEffect, useMemo, useState, type ReactNode } from "react";
import { Link, useLocation, useNavigate } from "@tanstack/react-router";
import {
  Bell, Building2, Check, ChevronDown, ChevronsUpDown, Fuel, Landmark, LifeBuoy, LogOut, Menu, PanelLeftClose, PanelLeftOpen, Search,
  ShieldCheck, House, ClipboardList, SlidersHorizontal,
} from "lucide-react";
import { toast } from "sonner";

import { supabase } from "@/integrations/supabase/client";
import { cn } from "@/lib/utils";
import { navSearchValue, visibleNav, type NavItem, type NavSection } from "@/lib/nav";
import { useWorkspace } from "@/lib/workspace";
import { useLanguage } from "@/lib/language-context";
import { isOrganizationOwner } from "@/lib/owner-mfa";
import { Brand } from "@/components/app/brand";
import { AuthenticatorDevices } from "@/components/app/authenticator-devices";
import { SupportDialog } from "@/components/app/support-dialog";
import { Button } from "@/components/ui/button";
import { CommandDialog, CommandEmpty, CommandGroup, CommandInput, CommandItem, CommandList } from "@/components/ui/command";
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuLabel, DropdownMenuSeparator, DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from "@/components/ui/sheet";

function itemPath(section: NavSection, item: NavItem): string {
  return item.live ?? `/planned/${section.slug}/${item.slug}`;
}

function useVisibleNav(): NavSection[] {
  const { canAnywhere } = useWorkspace();
  return useMemo(
    () =>
      visibleNav(canAnywhere),
    [canAnywhere],
  );
}

function NavLinkItem({ section, item, active, onNavigate }: { section: NavSection; item: NavItem; active: boolean; onNavigate?: () => void }) {
  const cls = cn(
    "flex items-center justify-between gap-2 rounded-md py-1.5 pl-9 pr-2 text-[13px] transition-colors",
    active ? "bg-sidebar-primary font-semibold text-sidebar-primary-foreground" : "text-sidebar-foreground/80 hover:bg-sidebar-accent hover:text-sidebar-accent-foreground",
  );
  const label = (
    <>
      <span className="truncate">{item.title}</span>
      {!item.live && (
        <span className={cn("shrink-0 rounded px-1 text-[10px] font-medium", active ? "bg-black/10" : "bg-white/10 text-sidebar-foreground/60")} title={`Planned for Phase ${item.phase}`}>
          P{item.phase}
        </span>
      )}
    </>
  );
  const common = { className: cls, ...(active ? { "aria-current": "page" as const } : {}), ...(onNavigate ? { onClick: onNavigate } : {}) };
  if (item.live) return <Link to={item.live} {...common}>{label}</Link>;
  return (
    <Link to="/planned/$section/$screen" params={{ section: section.slug, screen: item.slug }} {...common}>
      {label}
    </Link>
  );
}

function SidebarNav({ collapsed, onExpand, onNavigate }: { collapsed: boolean; onExpand?: () => void; onNavigate?: () => void }) {
  const sections = useVisibleNav();
  const { pathname } = useLocation();
  const isAt = (path: string) => pathname === path || (path !== "/" && path.split("/").length > 2 && pathname.startsWith(`${path}/`));
  const activeSection = sections.find((s) => s.items.some((i) => isAt(itemPath(s, i))))?.slug;
  const [open, setOpen] = useState<Record<string, boolean>>({});

  return (
    <nav aria-label="Main navigation" className="flex-1 overflow-y-auto px-2 py-3 [scrollbar-width:thin]">
      <ul className="space-y-0.5">
        {sections.map((section) => {
          const Icon = section.icon;
          const isOpen = open[section.slug] ?? section.slug === activeSection;
          const isActive = section.slug === activeSection;
          if (collapsed) {
            return (
              <li key={section.slug}>
                <button
                  type="button"
                  title={section.title}
                  aria-label={section.title}
                  onClick={() => {
                    setOpen((p) => ({ ...p, [section.slug]: true }));
                    onExpand?.();
                  }}
                  className={cn(
                    "flex h-9 w-full items-center justify-center rounded-md transition-colors",
                    isActive ? "bg-sidebar-primary text-sidebar-primary-foreground" : "text-sidebar-foreground/80 hover:bg-sidebar-accent hover:text-white",
                  )}
                >
                  <Icon className="size-[18px]" />
                </button>
              </li>
            );
          }
          return (
            <li key={section.slug}>
              <button
                type="button"
                aria-expanded={isOpen}
                onClick={() => setOpen((p) => ({ ...p, [section.slug]: !isOpen }))}
                className={cn(
                  "flex h-9 w-full items-center gap-2.5 rounded-md px-2.5 text-left text-[13.5px] font-medium transition-colors hover:bg-sidebar-accent hover:text-white",
                  isActive ? "text-white" : "text-sidebar-foreground",
                )}
              >
                <Icon className={cn("size-[18px] shrink-0", isActive && "text-primary")} />
                <span className="flex-1 truncate">{section.title}</span>
                <ChevronDown className={cn("size-4 shrink-0 opacity-60 transition-transform", isOpen && "rotate-180")} />
              </button>
              {isOpen && (
                <ul className="mb-1 mt-0.5 space-y-0.5">
                  {section.items.map((item) => (
                    <li key={item.slug}>
                      <NavLinkItem section={section} item={item} active={isAt(itemPath(section, item))} {...(onNavigate ? { onNavigate } : {})} />
                    </li>
                  ))}
                </ul>
              )}
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

function CommandPalette({ open, onOpenChange }: { open: boolean; onOpenChange: (open: boolean) => void }) {
  const sections = useVisibleNav();
  const navigate = useNavigate();
  const { t } = useLanguage();
  return (
    <CommandDialog open={open} onOpenChange={onOpenChange}>
      <CommandInput placeholder={t("searchScreens")} />
      <CommandList>
        <CommandEmpty>{t("noSearchResults")}</CommandEmpty>
        {sections.map((section) => (
          <CommandGroup key={section.slug} heading={section.title}>
            {section.items.map((item) => (
              <CommandItem
                key={item.slug}
                value={navSearchValue(section, item)}
                onSelect={() => {
                  onOpenChange(false);
                  if (item.live) void navigate({ to: item.live });
                  else void navigate({ to: "/planned/$section/$screen", params: { section: section.slug, screen: item.slug } });
                }}
              >
                <span className="flex-1">{item.title}</span>
                {!item.live && <span className="text-xs text-muted-foreground">Phase {item.phase}</span>}
              </CommandItem>
            ))}
          </CommandGroup>
        ))}
      </CommandList>
    </CommandDialog>
  );
}

function initials(name: string, email: string): string {
  const source = name.trim() || email;
  const parts = source.split(/[\s@.]+/).filter(Boolean);
  return ((parts[0]?.[0] ?? "") + (parts[1]?.[0] ?? "")).toUpperCase() || "U";
}

export function useSignOut() {
  return async () => {
    const { error } = await supabase.auth.signOut();
    if (error) toast.error("Sign-out could not be confirmed. Try again.");
  };
}

export function AppShell({ children }: { children: ReactNode }) {
  const ws = useWorkspace();
  const { language, setLanguage, t } = useLanguage();
  const signOut = useSignOut();
  const [collapsed, setCollapsed] = useState(false);
  const [mobileOpen, setMobileOpen] = useState(false);
  const [paletteOpen, setPaletteOpen] = useState(false);
  const [supportOpen, setSupportOpen] = useState(false);
  const [authenticatorsOpen, setAuthenticatorsOpen] = useState(false);
  const owner = isOrganizationOwner(ws.grants);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        setPaletteOpen((v) => !v);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  const roleLabel = ws.grants[0]?.roleName ?? "Member";
  const { pathname, hash } = useLocation();
  const home = "/dashboard" as const;
  const hasTasks = ws.canAnywhere("operations.view") || ws.canAnywhere("finance.view");
  const tasksActive = pathname === home && hash === "tasks";
  const [scopeOpen, setScopeOpen] = useState(false);
  const shellStations = ws.entityId ? ws.stations.filter((st) => st.legal_entity_id === ws.entityId) : ws.stations;

  return (
    <div className="flex min-h-screen bg-background">
      <aside
        className={cn(
          "sticky top-0 hidden h-screen shrink-0 flex-col border-r border-sidebar-border bg-sidebar transition-[width] duration-200 lg:flex",
          collapsed ? "w-16" : "w-[248px]",
        )}
      >
        <div className={cn("flex h-14 items-center border-b border-sidebar-border", collapsed ? "justify-center" : "justify-between px-4")}>
          <Link to={home} aria-label="GoFuel AI home"><Brand collapsed={collapsed} /></Link>
          {!collapsed && (
            <button type="button" onClick={() => setCollapsed(true)} aria-label="Collapse sidebar" className="rounded-md p-1.5 text-sidebar-foreground/70 hover:bg-sidebar-accent hover:text-white">
              <PanelLeftClose className="size-4" />
            </button>
          )}
        </div>
        <SidebarNav collapsed={collapsed} onExpand={() => setCollapsed(false)} />
        {collapsed ? (
          <button type="button" onClick={() => setCollapsed(false)} aria-label="Expand sidebar" className="m-2 flex h-9 items-center justify-center rounded-md text-sidebar-foreground/70 hover:bg-sidebar-accent hover:text-white">
            <PanelLeftOpen className="size-4" />
          </button>
        ) : (
          <div className="border-t border-sidebar-border px-4 py-3 text-[11px] leading-snug text-sidebar-foreground/60">
            Every litre. Every shilling. Every station.
          </div>
        )}
      </aside>

      <Sheet open={mobileOpen} onOpenChange={setMobileOpen}>
        <SheetContent side="left" className="flex w-[280px] flex-col gap-0 border-sidebar-border bg-sidebar p-0 text-sidebar-foreground [&>button]:text-white">
          <SheetHeader className="h-14 justify-center border-b border-sidebar-border px-4 text-left">
            <SheetTitle asChild><div><Brand /></div></SheetTitle>
            <SheetDescription className="sr-only">Main navigation</SheetDescription>
          </SheetHeader>
          <SidebarNav collapsed={false} onNavigate={() => setMobileOpen(false)} />
        </SheetContent>
      </Sheet>

      <div className="flex min-w-0 flex-1 flex-col pb-[calc(4rem+env(safe-area-inset-bottom))] lg:pb-0">
        <header className="sticky top-0 z-30 flex h-14 items-center gap-2 border-b bg-card px-3 md:px-5">
          <Button variant="ghost" size="icon" className="lg:hidden" aria-label="Open navigation" onClick={() => setMobileOpen(true)}>
            <Menu />
          </Button>

          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <button type="button" className="flex min-w-0 items-center gap-2 rounded-md border bg-background px-2.5 py-1.5 text-left hover:bg-secondary" aria-label="Switch organization">
                <Building2 className="size-4 shrink-0 text-gold-deep" />
                <span className="min-w-0">
                  <span className="hidden text-[10px] leading-none text-muted-foreground sm:block">{t("organization")}</span>
                  <span className="block max-w-[120px] truncate text-[13px] font-semibold leading-tight sm:max-w-[200px]">{ws.org.name}</span>
                </span>
                <ChevronsUpDown className="size-3.5 shrink-0 text-muted-foreground" />
              </button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="start" className="w-72">
              <DropdownMenuLabel>Your organizations</DropdownMenuLabel>
              {ws.orgs.map((o) => (
                <DropdownMenuItem key={o.id} onSelect={() => ws.setOrgId(o.id)}>
                  <span className="flex-1 truncate">{o.name}</span>
                  {o.isDemo && <span className="rounded bg-accent px-1.5 text-[10px] font-semibold text-gold-deep">DEMO</span>}
                  {o.id === ws.org.id && <Check className="size-4" />}
                </DropdownMenuItem>
              ))}
              <DropdownMenuSeparator />
              <DropdownMenuItem asChild><Link to="/onboarding">Add an organization</Link></DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>

          {ws.entities.length > 1 && (
            <div className="hidden xl:block">
              <Select value={ws.entityId ?? "all"} onValueChange={(v) => ws.setEntityId(v === "all" ? null : v)}>
                <SelectTrigger className="h-9 w-[200px] bg-background text-[13px]" aria-label={t("companyFilter")}>
                  <Landmark className="mr-1 size-4 shrink-0 text-gold-deep" />
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="all">{t("allCompanies")} ({ws.entities.length})</SelectItem>
                  {ws.entities.map((e) => <SelectItem key={e.id} value={e.id}>{e.name}</SelectItem>)}
                </SelectContent>
              </Select>
            </div>
          )}

          <div className="hidden md:block">
            <Select value={ws.stationId ?? "all"} onValueChange={(v) => ws.setStationId(v === "all" ? null : v)}>
              <SelectTrigger className="h-9 w-[190px] bg-background text-[13px]" aria-label="Station filter">
                <Fuel className="mr-1 size-4 shrink-0 text-gold-deep" />
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="all">All stations ({shellStations.length})</SelectItem>
                {shellStations.map((s) => <SelectItem key={s.id} value={s.id}>{s.name}</SelectItem>)}
              </SelectContent>
            </Select>
          </div>

          <button
            type="button"
            onClick={() => setPaletteOpen(true)}
            className="ml-auto flex h-9 items-center gap-2 rounded-md border bg-background px-3 text-[13px] text-muted-foreground hover:bg-secondary md:w-64"
            aria-label="Search screens"
          >
            <Search className="size-4" />
            <span className="hidden flex-1 text-left md:block">{t("searchScreens")}</span>
            <kbd className="hidden rounded border bg-secondary px-1.5 text-[10px] font-medium md:block">⌘K</kbd>
          </button>

          <Popover open={scopeOpen} onOpenChange={setScopeOpen}>
            <PopoverTrigger asChild>
              <Button variant="ghost" size="icon" className="xl:hidden shrink-0" aria-label="Filter stations and companies"><SlidersHorizontal /></Button>
            </PopoverTrigger>
            <PopoverContent align="end" className="w-72 space-y-3">
              <p className="font-semibold">{t("businessScope")}</p>
              {ws.entities.length > 1 && <div className="space-y-1"><label className="text-xs text-muted-foreground">{t("registeredCompany")}</label><Select value={ws.entityId ?? "all"} onValueChange={(v) => ws.setEntityId(v === "all" ? null : v)}><SelectTrigger aria-label={t("companyFilter")}><SelectValue /></SelectTrigger><SelectContent><SelectItem value="all">{t("allCompanies")}</SelectItem>{ws.entities.map((e) => <SelectItem key={e.id} value={e.id}>{e.name}</SelectItem>)}</SelectContent></Select></div>}
              <div className="space-y-1"><label className="text-xs text-muted-foreground">{t("station")}</label><Select value={ws.stationId ?? "all"} onValueChange={(v) => ws.setStationId(v === "all" ? null : v)}><SelectTrigger aria-label={t("stationFilter")}><SelectValue /></SelectTrigger><SelectContent><SelectItem value="all">{t("allStations")}</SelectItem>{shellStations.map((st) => <SelectItem key={st.id} value={st.id}>{st.name}</SelectItem>)}</SelectContent></Select></div>
              <Button className="w-full" onClick={() => setScopeOpen(false)}>{t("done")}</Button>
            </PopoverContent>
          </Popover>
          <Popover>
            <PopoverTrigger asChild>
              <Button variant="ghost" size="icon" className="hidden sm:inline-flex" aria-label="Notifications"><Bell /></Button>
            </PopoverTrigger>
            <PopoverContent align="end" className="w-72 text-sm">
              <p className="font-semibold">No notifications</p>
              <p className="mt-1 text-muted-foreground">Automatic notifications are not connected yet. Review operational tasks and discrepancies in Fuel Operations.</p>
            </PopoverContent>
          </Popover>

          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <button type="button" className="flex items-center gap-2 rounded-md py-1 pl-1 pr-2 hover:bg-secondary" aria-label="Account menu">
                <span className="inline-flex size-8 items-center justify-center rounded-full bg-primary text-xs font-bold text-primary-foreground">
                  {initials(ws.user.fullName, ws.user.email)}
                </span>
                <span className="hidden text-left lg:block">
                  <span className="block max-w-[140px] truncate text-[13px] font-semibold leading-tight">{ws.user.fullName || ws.user.email}</span>
                  <span className="block text-[11px] leading-tight text-muted-foreground">{roleLabel}</span>
                </span>
              </button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="w-60">
              <DropdownMenuLabel className="font-normal">
                <span className="block truncate text-sm font-semibold">{ws.user.fullName || "Signed in"}</span>
                <span className="block truncate text-xs text-muted-foreground">{ws.user.email}</span>
              </DropdownMenuLabel>
              <DropdownMenuSeparator />
              {ws.isPlatformAdmin && (
                <DropdownMenuItem asChild>
                  <Link to="/platform"><ShieldCheck /> Platform administration</Link>
                </DropdownMenuItem>
              )}
              {owner && <DropdownMenuItem onSelect={() => setAuthenticatorsOpen(true)}><ShieldCheck /> {t("mfaDevices")}</DropdownMenuItem>}
              {!ws.org.isDemo && <DropdownMenuItem onSelect={() => setSupportOpen(true)}><LifeBuoy /> Contact support</DropdownMenuItem>}
              <DropdownMenuLabel>{t("language")}</DropdownMenuLabel>
              <DropdownMenuItem onSelect={() => setLanguage("en")}>English {language === "en" && <Check className="ml-auto size-4" />}</DropdownMenuItem>
              <DropdownMenuItem onSelect={() => setLanguage("sw")}>Kiswahili {language === "sw" && <Check className="ml-auto size-4" />}</DropdownMenuItem>
              <DropdownMenuSeparator />
              <DropdownMenuItem onSelect={() => void signOut()}><LogOut /> Sign out</DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
        </header>
        {owner && authenticatorsOpen && <AuthenticatorDevices userId={ws.user.id} onClose={() => setAuthenticatorsOpen(false)} />}

        {ws.org.isDemo && (
          <div className="border-b border-gold/40 bg-accent px-4 py-1.5 text-center text-xs font-medium text-accent-foreground">
            Demonstration organization — all names and figures are fictional, and the data is read-only.
          </div>
        )}

        <div className="flex flex-wrap gap-x-3 gap-y-1 border-b bg-card px-3 py-2 text-xs text-muted-foreground md:hidden"><span>{ws.entities.find((e) => e.id === ws.entityId)?.name ?? t("allCompanies")}</span><span>·</span><span>{shellStations.find((st) => st.id === ws.stationId)?.name ?? t("allStations")}</span></div>
        <main className="flex-1 px-3 py-5 md:px-6">{children}</main>
        <nav aria-label="Mobile quick navigation" className="fixed inset-x-0 bottom-0 z-30 flex justify-around border-t bg-card pb-[env(safe-area-inset-bottom)] lg:hidden">
          <Link to={home} aria-current={pathname === home && !tasksActive ? "page" : undefined} className={cn("flex min-h-14 min-w-16 flex-col items-center justify-center gap-1 text-xs", pathname === home && !tasksActive ? "font-semibold text-gold-deep" : "text-muted-foreground")}><House className="size-5" />{t("home")}</Link>
          {hasTasks && <Link to={home} hash="tasks" aria-current={tasksActive ? "location" : undefined} className={cn("flex min-h-14 min-w-16 flex-col items-center justify-center gap-1 text-xs", tasksActive ? "font-semibold text-gold-deep" : "text-muted-foreground")}><ClipboardList className="size-5" />{t("tasks")}</Link>}
          <button type="button" onClick={() => setPaletteOpen(true)} className="flex min-h-14 min-w-16 flex-col items-center justify-center gap-1 text-xs text-muted-foreground"><Search className="size-5" />{t("search")}</button>
          <button type="button" onClick={() => setMobileOpen(true)} className="flex min-h-14 min-w-16 flex-col items-center justify-center gap-1 text-xs text-muted-foreground"><Menu className="size-5" />{t("more")}</button>
        </nav>
        <SupportDialog orgId={ws.org.id} open={supportOpen} onOpenChange={setSupportOpen} />
      </div>

      <CommandPalette open={paletteOpen} onOpenChange={setPaletteOpen} />
    </div>
  );
}
