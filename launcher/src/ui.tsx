import { cva, type VariantProps } from 'class-variance-authority'
import { clsx, type ClassValue } from 'clsx'
import { Check, ChevronDown, RotateCcw, X } from 'lucide-react'
import { Dialog as D, Select as S, Slider as Sl, Switch as Sw } from 'radix-ui'
import { useEffect, useState, type ComponentProps, type ReactNode, type Ref } from 'react'
import { twMerge } from 'tailwind-merge'
import { tr } from './i18n'

export const cn = (...inputs: ClassValue[]) => twMerge(clsx(inputs))

const button = cva(
  'inline-flex shrink-0 items-center justify-center gap-2 rounded-xl font-medium whitespace-nowrap transition-colors disabled:pointer-events-none disabled:opacity-40 [&_svg]:size-4 [&_svg]:shrink-0',
  {
    variants: {
      variant: {
        default: 'bg-foreground text-background hover:bg-foreground/85',
        outline: 'bg-white/14 hover:bg-white/24',
        ghost: 'text-muted hover:bg-hover hover:text-foreground',
      },
      size: {
        default: 'h-9 px-4',
        sm: 'h-8 px-3 text-[13px]',
        lg: 'h-13 rounded-full px-8 text-base',
        icon: 'size-8',
      },
    },
    defaultVariants: { variant: 'default', size: 'default' },
  },
)

export function Button({ className, variant, size, ...props }: ComponentProps<'button'> & VariantProps<typeof button>) {
  return <button type="button" className={cn(button({ variant, size }), className)} {...props} />
}

export function Switch(props: ComponentProps<typeof Sw.Root>) {
  return (
    <Sw.Root
      {...props}
      className="h-[22px] w-[38px] shrink-0 rounded-full border border-transparent bg-strong transition-colors disabled:opacity-40 data-[state=checked]:bg-foreground"
    >
      <Sw.Thumb className="block size-4 translate-x-0.5 rounded-full bg-background transition-transform data-[state=checked]:translate-x-[18px]" />
    </Sw.Root>
  )
}

export type Option = [value: string, label: string]

export function Select({
  value,
  options,
  onChange,
  disabled,
  label,
  className,
}: {
  value: string
  options: Option[]
  onChange: (value: string) => void
  disabled?: boolean
  label: string
  className?: string
}) {
  return (
    <S.Root value={value} onValueChange={onChange} disabled={disabled}>
      <S.Trigger
        aria-label={label}
        className={cn(
          'flex h-9 w-52 shrink-0 items-center justify-between gap-2 rounded-xl bg-raised px-3 text-left transition-colors hover:bg-hover disabled:opacity-40 [&>span]:truncate',
          className,
        )}
      >
        <S.Value placeholder={tr('Choose', 'Выбрать')} />
        <ChevronDown className="size-4 shrink-0 text-faint" />
      </S.Trigger>
      <S.Portal>
        <S.Content
          position="popper"
          sideOffset={4}
          className="animate-in z-50 max-h-[min(360px,var(--radix-select-content-available-height))] min-w-(--radix-select-trigger-width) glass-pop overflow-hidden rounded-xl border shadow-2xl"
        >
          <S.Viewport className="p-1">
            {options.map(([id, text]) => (
              <S.Item
                key={id}
                value={id}
                className="flex h-8 items-center justify-between gap-4 rounded-lg px-2 outline-none data-[highlighted]:bg-hover"
              >
                <S.ItemText>{text}</S.ItemText>
                <S.ItemIndicator>
                  <Check className="size-4" />
                </S.ItemIndicator>
              </S.Item>
            ))}
          </S.Viewport>
        </S.Content>
      </S.Portal>
    </S.Root>
  )
}

export function Segmented({
  value,
  options,
  onChange,
  disabled,
  label,
}: {
  value: string
  options: Option[]
  onChange: (value: string) => void
  disabled?: boolean
  label: string
}) {
  return (
    <div role="radiogroup" aria-label={label} className={cn('flex shrink-0 rounded-xl bg-raised p-0.5', disabled && 'opacity-40')}>
      {options.map(([id, text]) => (
        <button
          key={id}
          type="button"
          role="radio"
          aria-checked={id === value}
          disabled={disabled}
          onClick={() => id !== value && onChange(id)}
          className={cn(
            'h-8 rounded-[10px] px-3 text-[13px] font-medium whitespace-nowrap transition-colors',
            id === value ? 'bg-foreground text-background' : 'text-muted hover:text-foreground',
          )}
        >
          {text}
        </button>
      ))}
    </div>
  )
}

export function Slider({
  value,
  min,
  max,
  step,
  onChange,
  label,
  disabled,
}: {
  value: number
  min: number
  max: number
  step: number
  onChange: (value: number) => void
  label: string
  disabled?: boolean
}) {
  const [live, setLive] = useState(value)
  useEffect(() => setLive(value), [value])
  return (
    <div className={cn('flex w-60 shrink-0 items-center gap-3', disabled && 'opacity-40')}>
      <Sl.Root
        className="relative flex h-5 flex-1 touch-none items-center"
        value={[Math.min(max, Math.max(min, live))]}
        {...{ min, max, step, disabled }}
        onValueChange={([next]) => setLive(next)}
        onValueCommit={([next]) => onChange(next)}
      >
        <Sl.Track className="relative h-1 flex-1 rounded-full bg-strong">
          <Sl.Range className="absolute h-full rounded-full bg-foreground" />
        </Sl.Track>
        <Sl.Thumb aria-label={label} className="block size-4 rounded-full bg-foreground shadow" />
      </Sl.Root>
      <span className="w-14 text-right tabular-nums text-muted">{live}</span>
    </div>
  )
}

export function Input({ className, ...props }: ComponentProps<'input'>) {
  return (
    <input
      spellCheck={false}
      className={cn('h-9 rounded-xl border border-transparent bg-raised px-3 outline-none select-text placeholder:text-faint focus:border-foreground disabled:opacity-40', className)}
      {...props}
    />
  )
}

/** A number that may be left empty; saved when the field is left or Enter is pressed. */
export function NumberInput({
  value,
  onChange,
  unit,
  placeholder,
  min,
  decimal,
  label,
  disabled,
}: {
  value: number | null
  onChange: (value: number | null) => void
  unit?: string
  placeholder: string
  min?: number
  decimal?: boolean
  label: string
  disabled?: boolean
}) {
  const [text, setText] = useState(value?.toString() ?? '')
  useEffect(() => setText(value?.toString() ?? ''), [value])
  const commit = () => {
    const number = text.trim() === '' ? null : Number(text.replace(',', '.'))
    const bad = number !== null && (!Number.isFinite(number) || (!decimal && !Number.isInteger(number)) || (min != null && number < min))
    if (bad) setText(value?.toString() ?? '')
    else if (number !== value) onChange(number)
  }
  return (
    <label className="relative shrink-0">
      <Input
        aria-label={label}
        className="w-36 pr-11 tabular-nums"
        inputMode="decimal"
        {...{ placeholder, disabled }}
        value={text}
        onChange={e => setText(e.target.value)}
        onBlur={commit}
        onKeyDown={e => e.key === 'Enter' && e.currentTarget.blur()}
      />
      {unit && <span className="pointer-events-none absolute top-2 right-3 text-faint">{unit}</span>}
    </label>
  )
}

export function Progress({ value }: { value: number | null }) {
  return (
    <div role="progressbar" aria-valuenow={value ?? undefined} className="h-1 w-full overflow-hidden rounded-full bg-raised">
      <div
        className={cn('h-full rounded-full bg-foreground transition-[width] duration-300', value === null && 'w-1/3 animate-pulse')}
        style={value === null ? undefined : { width: `${Math.min(100, value)}%` }}
      />
    </div>
  )
}

export function Tag({ children, solid }: { children: ReactNode; solid?: boolean }) {
  return (
    <span className={cn('inline-flex h-5 shrink-0 items-center rounded px-1.5 text-xs font-medium', solid ? 'bg-foreground text-background' : 'bg-raised text-muted')}>
      {children}
    </span>
  )
}

/** One setting: what it is on the left, its control on the right. */
export function Row({
  title,
  hint,
  tag,
  onReset,
  children,
}: {
  title: ReactNode
  hint?: ReactNode
  tag?: ReactNode
  /** Given when the value differs from its default. */
  onReset?: () => void
  children?: ReactNode
}) {
  return (
    <div className="flex min-h-16 items-center gap-6 border-b py-3 last:border-b-0">
      <div className="min-w-0 flex-1">
        <div className="flex items-center gap-2 font-medium">
          <span className="min-w-0 wrap-anywhere">{title}</span>
          {tag}
        </div>
        {hint && <div className="mt-0.5 max-w-[62ch] text-[13px] text-muted">{hint}</div>}
      </div>
      <div className="flex shrink-0 items-center gap-2">
        {onReset && (
          <Button variant="ghost" size="icon" onClick={onReset} aria-label={tr('Back to default', 'Вернуть по умолчанию')} title={tr('Back to default', 'Вернуть по умолчанию')}>
            <RotateCcw />
          </Button>
        )}
        {children}
      </div>
    </div>
  )
}

export function Section({ id, title, hint, action, children }: { id?: string; title?: string; hint?: string; action?: ReactNode; children: ReactNode }) {
  return (
    <section id={id} className="mb-10">
      {title && (
        <div className="flex items-end justify-between gap-6 border-b pb-3">
          <div>
            <h2 className="text-base font-semibold">{title}</h2>
            {hint && <p className="mt-0.5 max-w-[68ch] text-[13px] text-muted">{hint}</p>}
          </div>
          {action}
        </div>
      )}
      {children}
    </section>
  )
}

/** The column on the left of a page: its places, or what sums the page up. */
export function Side({ title, children }: { title: string; children: ReactNode }) {
  return (
    <aside className="flex h-full w-60 shrink-0 flex-col overflow-y-auto pt-7 pb-6 pl-3">
      <h1 className="mb-6 px-3 text-[28px] leading-tight font-semibold tracking-[-0.025em]">{title}</h1>
      {children}
    </aside>
  )
}

export function SideNav({ label, value, options, onChange }: { label: string; value: string; options: Option[]; onChange: (value: string) => void }) {
  return (
    <nav aria-label={label} className="flex flex-col gap-0.5">
      {options.map(([id, text]) => (
        <button
          key={id}
          type="button"
          aria-current={id === value ? 'true' : undefined}
          onClick={() => onChange(id)}
          className={cn('rounded-xl px-3 py-2 text-left font-medium transition-colors', id === value ? 'bg-foreground text-black' : 'text-muted hover:bg-hover hover:text-foreground')}
        >
          {text}
        </button>
      ))}
    </nav>
  )
}

export function Page({
  title,
  hint,
  action,
  children,
  scroller,
  onScroll,
}: {
  /** Left out where the column on the left says it. */
  title?: string
  hint?: string
  action?: ReactNode
  children: ReactNode
  scroller?: Ref<HTMLDivElement>
  onScroll?: () => void
}) {
  return (
    <div ref={scroller} onScroll={onScroll} className="h-full overflow-y-auto overflow-x-hidden [scrollbar-gutter:stable]">
      <div className="mx-auto px-9 pt-7 pb-10">
        {(title || hint || action) && <header className="mb-8 flex items-start justify-between gap-6">
          <div>
            {title && <h2 className="mb-1.5 text-[22px] leading-tight font-semibold tracking-[-0.02em]">{title}</h2>}
            {hint && <p className="max-w-[68ch] text-muted">{hint}</p>}
          </div>
          {action && <div className="flex shrink-0 gap-2">{action}</div>}
        </header>}
        {children}
      </div>
    </div>
  )
}

export function Dialog({
  open,
  onClose,
  title,
  hint,
  children,
}: {
  open: boolean
  onClose: () => void
  title: string
  hint?: string
  children: ReactNode
}) {
  return (
    <D.Root open={open} onOpenChange={next => !next && onClose()}>
      <D.Portal>
        <D.Overlay className="fixed inset-0 z-40 bg-black/45" />
        <D.Content
          aria-describedby={undefined}
          className="animate-in fixed top-1/2 left-1/2 z-50 w-[460px] -translate-x-1/2 -translate-y-1/2 glass-pop rounded-3xl border p-6 shadow-2xl outline-none"
        >
          <D.Title className="pr-8 text-lg font-semibold tracking-tight">{title}</D.Title>
          {hint && <p className="mt-1.5 text-muted">{hint}</p>}
          <div className="mt-5">{children}</div>
          <D.Close className="absolute top-5 right-5 text-faint hover:text-foreground" aria-label={tr('Close', 'Закрыть')}>
            <X className="size-4" />
          </D.Close>
        </D.Content>
      </D.Portal>
    </D.Root>
  )
}

export function Confirm({
  open,
  onClose,
  onConfirm,
  title,
  hint,
  action,
}: {
  open: boolean
  onClose: () => void
  onConfirm: () => void
  title: string
  hint: string
  action: string
}) {
  return (
    <Dialog {...{ open, onClose, title, hint }}>
      <div className="flex justify-end gap-2">
        <Button variant="outline" onClick={onClose}>
          {tr('Cancel', 'Отмена')}
        </Button>
        <Button
          onClick={() => {
            onClose()
            onConfirm()
          }}
        >
          {action}
        </Button>
      </div>
    </Dialog>
  )
}
