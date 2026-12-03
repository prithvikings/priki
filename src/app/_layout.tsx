import { useEffect } from "react";
import { Stack } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { colors } from "@/theme";
import { getSupabaseClient } from "@/lib/supabase/client";
import { NotesProvider } from "@/features/notes/NotesProvider";
import { DailyUsProvider } from "@/features/daily-us/DailyUsProvider";
import { MemoriesProvider } from "@/features/memories/MemoriesProvider";
import { AffectionProvider } from "@/features/affection/AffectionProvider";
import { DatesProfileProvider } from "@/features/dates-profile/DatesProfileProvider";
import { NotificationsProvider } from "@/features/notifications/NotificationsProvider";

export default function RootLayout() {
  useEffect(() => {
    let isMounted = true;

    async function verifySupabaseConnection() {
      try {
        const supabase = getSupabaseClient();
        const { data, error } = await supabase.auth.getSession();

        if (!isMounted) return;

        if (error) {
          console.error("[Supabase] Session check failed:", error.message);
          return;
        }

        console.info("[Supabase] Client initialized successfully.");
        console.info(
          "[Supabase] Session status:",
          data.session ? "Existing session found." : "No active session.",
        );
      } catch (error) {
        if (!isMounted) return;

        console.error(
          "[Supabase] Client initialization failed:",
          error instanceof Error ? error.message : "Unknown initialization error.",
        );
      }
    }

    void verifySupabaseConnection();

    return () => {
      isMounted = false;
    };
  }, []);

  return (
    <NotificationsProvider>
      <NotesProvider>
        <DatesProfileProvider>
          <DailyUsProvider>
            <MemoriesProvider>
              <AffectionProvider>
                <StatusBar style="dark" />
                <Stack
                  screenOptions={{
                    headerShown: false,
                    contentStyle: { backgroundColor: colors.background },
                    animation: "fade",
                  }}
                >
                  <Stack.Screen name="(tabs)" />
                </Stack>
              </AffectionProvider>
            </MemoriesProvider>
          </DailyUsProvider>
        </DatesProfileProvider>
      </NotesProvider>
    </NotificationsProvider>
  );
}
