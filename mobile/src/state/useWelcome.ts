import { useRouter } from "expo-router";
import { useEffect } from "react";
import { settings } from "@/state/app";

export function useWelcome(): void {
  const router = useRouter();
  useEffect(() => {
    if (!settings.current().welcomed) router.push("/welcome");
  }, [router]);
}
