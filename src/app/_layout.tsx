import { Stack } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { colors } from "@/theme";
import { AuthProvider } from "@/features/auth";
import { NotesProvider } from "@/features/notes/NotesProvider";
import { DailyUsProvider } from "@/features/daily-us/DailyUsProvider";
import { MemoriesProvider } from "@/features/memories/MemoriesProvider";
import { AffectionProvider } from "@/features/affection/AffectionProvider";
import { DatesProfileProvider } from "@/features/dates-profile/DatesProfileProvider";
import { NotificationsProvider } from "@/features/notifications/NotificationsProvider";

export default function RootLayout() {
  return (
    <AuthProvider>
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
    </AuthProvider>
  );
}
