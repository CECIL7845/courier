# Pull request to review: the Delivered button (React Native)

This is a pull request from Kwesi, a newer engineer on the team, on the courier app. Review it as you would on a client project. The repository is not included; the changed files are below. There is a Flutter version of the same change in `courier-pr.md`: review the one in the framework you built with.

---

**Title:** Add the Delivered button

**Description:**

Adds a Delivered button to each delivery. It removes the row straight away so the courier sees it work, then tells the server. It retries up to 5 times because the signal is bad. I also keep the list fresh by reloading every 2 seconds. Tested on my own phone and it works fine. I turned off font scaling so everything fits.

**Files changed:** `src/api.ts`, `src/DeliveriesScreen.tsx`, `src/__tests__/DeliveriesScreen.test.tsx`

---

## src/api.ts

```ts
const BASE_URL = 'http://10.0.2.2:4000';
const TOKEN = 'courier-demo-token';

export type Delivery = {
  id: number;
  customerName: string;
  amount: number;
  scheduledAt: string;
  phone: string;
};

export async function fetchDeliveries(): Promise<Delivery[]> {
  const res = await fetch(`${BASE_URL}/deliveries?limit=50&page=1`, {
    headers: { Authorization: `Bearer ${TOKEN}` },
  });
  const data = await res.json();
  console.log(JSON.stringify(data));
  return data.items;
}

export async function markDelivered(id: number, cash: number): Promise<boolean> {
  for (let i = 0; i < 5; i++) {
    try {
      const res = await fetch(`${BASE_URL}/deliveries/${id}/complete`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${TOKEN}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ cashCollected: cash, deliveredAt: new Date().toString() }),
      });
      if (res.status === 200) return true;
    } catch (e) {}
  }
  return false;
}
```

## src/DeliveriesScreen.tsx

```tsx
import React, { useEffect, useState } from 'react';
import { Alert, Button, ScrollView, Text, View } from 'react-native';
import { Delivery, fetchDeliveries, markDelivered } from './api';

export default function DeliveriesScreen() {
  const [deliveries, setDeliveries] = useState<Delivery[]>([]);

  useEffect(() => {
    load();
    setInterval(load, 2000);
  }, []);

  async function load() {
    const d = await fetchDeliveries();
    setDeliveries(d);
  }

  async function deliver(d: Delivery) {
    setDeliveries(deliveries.filter((x) => x.id !== d.id));
    const ok = await markDelivered(d.id, d.amount);
    if (!ok) Alert.alert('Error');
  }

  return (
    <ScrollView>
      {deliveries.map((d) => (
        <View key={d.id} style={{ flexDirection: 'row', padding: 8 }}>
          <View style={{ flex: 1 }}>
            <Text style={{ fontSize: 14 }} allowFontScaling={false}>{d.customerName}</Text>
            <Text allowFontScaling={false}>£{d.amount.toFixed(2)} • {d.phone.replace('+44', '0')}</Text>
          </View>
          <Button title="Delivered" onPress={() => deliver(d)} />
        </View>
      ))}
    </ScrollView>
  );
}
```

## src/__tests__/DeliveriesScreen.test.tsx

```tsx
import React from 'react';
import { render, screen } from '@testing-library/react-native';
import DeliveriesScreen from '../DeliveriesScreen';

test('shows deliveries', async () => {
  render(<DeliveriesScreen />);
  await new Promise((r) => setTimeout(r, 3000));
  expect(screen.getAllByText(/£/).length).toBeGreaterThan(0);
});
```
