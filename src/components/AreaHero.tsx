import { useTranslations } from "next-intl";
import AmberSculpture from "@/components/AmberSculpture";

export default function AreaHero() {
  const t = useTranslations("hero");
  const nav = useTranslations("navigation");
  return (
    <section className="studio-hero">
      <div className="hero-stage">
        <div className="hero-art" aria-hidden="true">
          <AmberSculpture />
        </div>
        <div className="hero-copy">
          <p className="studio-kicker">
            <span />
            Digital engineering studio
          </p>
          <h1>
            {t("title")
              .split("\n")
              .map((line) => (
                <span key={line}>{line}</span>
              ))}
          </h1>
          <p className="hero-summary">{t("subtitle")}</p>
          <div className="hero-actions">
            <a className="studio-button" href="#services">
              {nav("services")} <span aria-hidden="true">↗</span>
            </a>
            <a className="studio-text-link" href="#contact">
              {t("button")} <span aria-hidden="true">↗</span>
            </a>
          </div>
        </div>
      </div>
      <div className="hero-foot">
        <a href="#services">
          <span aria-hidden="true">↓</span> {t("scroll")}
        </a>
        <span>
          WEBHANI <b>/</b> EST. 2016
        </span>
      </div>
    </section>
  );
}
