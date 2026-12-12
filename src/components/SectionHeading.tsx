type SectionHeadingProps = {
  eyebrow: string;
  title: string;
  description?: string;
  className?: string;
};

export default function SectionHeading({
  eyebrow,
  title,
  description,
  className = "mb-16",
}: SectionHeadingProps) {
  const showEyebrow = title.trim().toLowerCase() !== eyebrow.toLowerCase();

  return (
    <div className={className}>
      {showEyebrow && (
        <span
          aria-hidden="true"
          className="reveal mb-3 block text-xs font-semibold tracking-[0.16em] uppercase text-amber-700 dark:text-amber-400"
        >
          {eyebrow}
        </span>
      )}
      <h2 className="reveal text-4xl md:text-6xl font-medium leading-tight tracking-[-0.045em] text-gray-900 dark:text-gray-100">
        {title}
      </h2>
      {description && (
        <p className="reveal reveal-delay-2 mt-4 text-lg text-gray-500 dark:text-gray-400 leading-relaxed max-w-2xl">
          {description}
        </p>
      )}
    </div>
  );
}
