import { useEffect, useState } from "react";
import { api } from "./bridge";
import { t } from "./i18n";
import { Toggle } from "./Toggle";
import type { LoginStart } from "./types";

/** Start at login. Shows nothing where the system does not offer it. */
export function LoginStartRow() {
  const [state, setState] = useState<LoginStart | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  useEffect(() => {
    let active = true;
    // The person can also change it in System Settings and come back.
    const read = () =>
      void api
        .loginStart()
        .then((next) => active && setState(next))
        .catch(() => undefined);
    read();
    window.addEventListener("focus", read);
    return () => {
      active = false;
      window.removeEventListener("focus", read);
    };
  }, []);
  if (!state) return null;
  const change = async (enabled: boolean) => {
    setBusy(true);
    setError("");
    try {
      setState(await api.setLoginStart(enabled));
    } catch (e) {
      setError(String(e instanceof Error ? e.message : e));
    } finally {
      setBusy(false);
    }
  };
  return (
    <div className="setting-row">
      <div>
        <strong>{t("Mac açılınca başlat")}</strong>
        <p>
          {state === "blocked"
            ? t(
                "Sistem Ayarları’nda kapatılmış. Anahtara basıp açılan listede Deskody’yi aç.",
              )
            : t("Oturum açtığında Deskody arka planda hazır olur.")}
        </p>
        {error && (
          <p className="setting-error" role="alert">
            {t(error)}
          </p>
        )}
      </div>
      <Toggle
        label={t("Mac açılınca başlat")}
        checked={state === "on"}
        disabled={busy}
        onChange={(enabled) => void change(enabled)}
      />
    </div>
  );
}
