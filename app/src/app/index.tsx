import { StyleSheet, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

// Placeholder home screen from APP-01. The map home replaces it (MAP-08).
export default function Home() {
  return (
    <SafeAreaView style={styles.screen}>
      <View style={styles.center}>
        <Text style={styles.title}>NOW</Text>
        <Text style={styles.subtitle}>Development build</Text>
      </View>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1 },
  center: { flex: 1, alignItems: 'center', justifyContent: 'center', gap: 8 },
  title: { fontSize: 40, fontWeight: '700' },
  subtitle: { fontSize: 16, opacity: 0.7 },
});
