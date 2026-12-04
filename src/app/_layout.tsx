import { Stack } from "expo-router";
import { StatusBar } from "expo-status-bar";
import { colors } from "@/theme";
import { AuthProvider } from "@/features/auth";
import { IdentityProvider } from "@/features/identity";
import { RelationshipProvider } from "@/features/relationship";
import { NotificationsProvider } from "@/features/notifications/NotificationsProvider";
import { NotesProvider } from "@/features/notes/NotesProvider";
import { DatesProfileProvider } from "@/features/dates-profile/DatesProfileProvider";
import { DailyUsProvider } from "@/features/daily-us/DailyUsProvider";
import { MemoriesProvider } from "@/features/memories/MemoriesProvider";
import { AffectionProvider } from "@/features/affection/AffectionProvider";

export default function RootLayout() {
  return (
    <AuthProvider>
      <IdentityProvider>
        <RelationshipProvider>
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
                        <Stack.Screen name="auth/index" />
                        <Stack.Screen name="onboarding/index" />
                      </Stack>
                    </AffectionProvider>
                  </MemoriesProvider>
                </DailyUsProvider>
              </DatesProfileProvider>
            </NotesProvider>
          </NotificationsProvider>
        </RelationshipProvider>
      </IdentityProvider>
    </AuthProvider>
  );
}
