import { Download } from "lucide-react";
import { t } from "./i18n";
import type { UpdateStatus } from "./types";

/** Offers a new version on every page and follows its installation. */
export function UpdateBanner({
  status,
  onInstall,
}: {
  status: UpdateStatus | null;
  onInstall: () => void;
}) {
  if (!status || (!status.version && !status.error)) return null;
  const { version, phase, progress, error } = status;
  return (
    <section className="update-banner" aria-label={t("Güncelleme")}>
      <Download size={18} />
      <div>
        <strong>
          {version ? t("Deskody {} hazır", version) : t("Güncelleme")}
        </strong>
        {error ? (
          <p role="alert">{t(error)}</p>
        ) : (
          <p>
            {phase === "downloading"
              ? progress === null
                ? t("İndiriliyor…")
                : t("İndiriliyor… %{}", String(progress))
              : phase === "installing"
                ? t("Kuruluyor. Deskody birazdan yeniden açılacak.")
                : t("Ayarların korunur, Deskody kendiliğinden yeniden açılır.")}
          </p>
        )}
        {phase === "downloading" && (
          <div
            className="update-progress"
            role="progressbar"
            aria-label={t("Güncelleme")}
            aria-valuemin={0}
            aria-valuemax={100}
            aria-valuenow={progress ?? undefined}
          >
            <span style={{ width: `${progress ?? 0}%` }} />
          </div>
        )}
      </div>
      {phase === "idle" && (
        <button className="button primary" onClick={onInstall}>
          {error ? t("Yeniden dene") : t("Güncelle")}
        </button>
      )}
    </section>
  );
}
