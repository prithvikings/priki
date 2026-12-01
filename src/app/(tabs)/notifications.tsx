import { useMemo, useState } from "react";
import { Alert, Pressable, StyleSheet, View } from "react-native";
import { Ionicons } from "@expo/vector-icons";
import { useRouter } from "expo-router";
import { AppHeader, PrikiText, ScreenContainer } from "@/components";
import { useNotifications, type AppNotification, type NotificationKind } from "@/features/notifications/NotificationsProvider";
import { colors, radius, spacing } from "@/theme";

type Filter = "all" | "unread";

const notificationIcons: Record<NotificationKind, keyof typeof Ionicons.glyphMap> = {
  "daily-us": "chatbubble-ellipses-outline",
  meeting: "calendar-outline",
  note: "mail-outline",
  memory: "images-outline",
  affection: "heart-outline",
};

const notificationColors: Record<NotificationKind, string> = {
  "daily-us": "#F4DCE4",
  meeting: "#F8E8D7",
  note: "#F7E5E9",
  memory: "#E7EEE8",
  affection: "#F3E6F1",
};

function NotificationRow({ item, onPress }: { item: AppNotification; onPress: () => void }) {
  return (
    <Pressable accessibilityRole="button" onPress={onPress} style={({ pressed }) => [styles.notificationRow, !item.read && styles.unreadRow, pressed && styles.pressed]}>
      <View style={[styles.iconWrap, { backgroundColor: notificationColors[item.kind] }]}>
        <Ionicons name={notificationIcons[item.kind]} size={21} color={colors.accent} />
      </View>
      <View style={styles.notificationCopy}>
        <View style={styles.titleRow}>
          <PrikiText variant="title" style={styles.notificationTitle}>{item.title}</PrikiText>
          {!item.read ? <View style={styles.unreadDot} /> : null}
        </View>
        <PrikiText variant="caption" style={styles.message}>{item.message}</PrikiText>
        <PrikiText variant="caption" style={styles.time}>{item.timeLabel}</PrikiText>
      </View>
      <Ionicons name="chevron-forward" size={17} color={colors.textTertiary} />
    </Pressable>
  );
}

export default function NotificationsScreen() {
  const router = useRouter();
  const { notifications, unreadCount, markAsRead, markAllAsRead, clearAll } = useNotifications();
  const [filter, setFilter] = useState<Filter>("all");
  const visibleNotifications = useMemo(
    () => filter === "unread" ? notifications.filter((item) => !item.read) : notifications,
    [filter, notifications],
  );

  const openNotification = (item: AppNotification) => {
    markAsRead(item.id);
    const routes: Record<NotificationKind, string> = {
      "daily-us": "/(tabs)/daily-us",
      meeting: "/(tabs)/dates",
      note: "/(tabs)/notes",
      memory: "/(tabs)/memories",
      affection: "/(tabs)/affection",
    };
    router.push(routes[item.kind] as never);
  };

  const confirmClear = () => Alert.alert("Clear all notifications?", "This will remove all notifications from this temporary inbox.", [
    { text: "Cancel", style: "cancel" },
    { text: "Clear all", style: "destructive", onPress: clearAll },
  ]);

  return (
    <ScreenContainer contentStyle={styles.content}>
      <AppHeader title="Notifications" eyebrow="A LITTLE NOTE FOR YOU" onNotificationPress={() => undefined} />
      <View style={styles.intro}>
        <View style={styles.introCopy}>
          <PrikiText variant="display">Little things,</PrikiText>
          <PrikiText variant="display" style={styles.accent}>when they happen.</PrikiText>
          <PrikiText variant="caption" style={styles.subtitle}>A quiet place for updates from your little world.</PrikiText>
        </View>
        <View style={styles.unreadCount}>
          <PrikiText variant="h2" style={styles.unreadNumber}>{unreadCount}</PrikiText>
          <PrikiText variant="caption" style={styles.unreadLabel}>unread</PrikiText>
        </View>
      </View>

      <View style={styles.toolbar}>
        <View style={styles.filters}>
          <Pressable onPress={() => setFilter("all")} style={[styles.filter, filter === "all" && styles.activeFilter]}>
            <PrikiText variant="caption" style={[styles.filterText, filter === "all" && styles.activeFilterText]}>All</PrikiText>
          </Pressable>
          <Pressable onPress={() => setFilter("unread")} style={[styles.filter, filter === "unread" && styles.activeFilter]}>
            <PrikiText variant="caption" style={[styles.filterText, filter === "unread" && styles.activeFilterText]}>Unread {unreadCount > 0 ? `· ${unreadCount}` : ""}</PrikiText>
          </Pressable>
        </View>
        <View style={styles.actions}>
          {unreadCount > 0 ? <Pressable onPress={markAllAsRead} hitSlop={8}><PrikiText variant="caption" style={styles.actionText}>Mark all read</PrikiText></Pressable> : null}
          {notifications.length > 0 ? <Pressable onPress={confirmClear} hitSlop={8}><Ionicons name="trash-outline" size={18} color={colors.textTertiary} /></Pressable> : null}
        </View>
      </View>

      {visibleNotifications.length > 0 ? (
        <View style={styles.list}>
          {visibleNotifications.map((item) => <NotificationRow key={item.id} item={item} onPress={() => openNotification(item)} />)}
        </View>
      ) : (
        <View style={styles.empty}>
          <View style={styles.emptyIcon}><Ionicons name="notifications-off-outline" size={28} color={colors.accent} /></View>
          <PrikiText variant="h3">{filter === "unread" ? "You’re all caught up" : "A little quiet here"}</PrikiText>
          <PrikiText variant="caption" style={styles.emptyText}>{filter === "unread" ? "No unread notifications. Enjoy the calm." : "When something happens in your little world, you’ll find it here."}</PrikiText>
          {filter === "unread" ? <Pressable onPress={() => setFilter("all")}><PrikiText variant="caption" style={styles.actionText}>View all notifications</PrikiText></Pressable> : null}
        </View>
      )}
      <PrikiText variant="caption" style={styles.temporaryNote}>Demo notifications · Stored temporarily in app memory</PrikiText>
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  content: { paddingTop: spacing.md, paddingBottom: spacing["4xl"], gap: spacing.lg },
  intro: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: spacing.md },
  introCopy: { flex: 1, gap: 0 },
  accent: { color: colors.accent },
  subtitle: { color: colors.textSecondary, marginTop: spacing.sm, lineHeight: 20 },
  unreadCount: { width: 68, height: 68, borderRadius: radius.lg, backgroundColor: "#FBEAE8", alignItems: "center", justifyContent: "center" },
  unreadNumber: { color: colors.accent, lineHeight: 29 },
  unreadLabel: { color: colors.textSecondary, fontSize: 10 },
  toolbar: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: spacing.sm },
  filters: { flexDirection: "row", gap: spacing.xs, backgroundColor: colors.surfaceMuted, borderRadius: radius.pill, padding: 4 },
  filter: { paddingHorizontal: spacing.md, paddingVertical: spacing.sm, borderRadius: radius.pill },
  activeFilter: { backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border },
  filterText: { color: colors.textSecondary },
  activeFilterText: { color: colors.accent, fontWeight: "600" },
  actions: { flexDirection: "row", alignItems: "center", gap: spacing.md },
  actionText: { color: colors.accent, fontWeight: "600" },
  list: { gap: spacing.sm },
  notificationRow: { flexDirection: "row", alignItems: "center", gap: spacing.md, padding: spacing.md, borderRadius: radius.lg, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border },
  unreadRow: { backgroundColor: "#FFFAF8", borderColor: colors.borderStrong },
  iconWrap: { width: 46, height: 46, borderRadius: radius.md, alignItems: "center", justifyContent: "center" },
  notificationCopy: { flex: 1, gap: 4 },
  titleRow: { flexDirection: "row", alignItems: "center", gap: spacing.xs },
  notificationTitle: { flex: 1, fontSize: 14 },
  unreadDot: { width: 7, height: 7, borderRadius: radius.pill, backgroundColor: colors.accent },
  message: { color: colors.textSecondary, lineHeight: 18 },
  time: { color: colors.textTertiary, fontSize: 10, marginTop: 2 },
  empty: { alignItems: "center", paddingVertical: spacing["5xl"], paddingHorizontal: spacing.xl, gap: spacing.sm },
  emptyIcon: { width: 64, height: 64, borderRadius: radius.pill, backgroundColor: colors.surfaceMuted, alignItems: "center", justifyContent: "center", marginBottom: spacing.sm },
  emptyText: { color: colors.textSecondary, textAlign: "center", lineHeight: 20 },
  temporaryNote: { color: colors.textTertiary, textAlign: "center", marginTop: spacing.sm },
  pressed: { opacity: 0.8 },
});
