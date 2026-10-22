import { describe, expect, it, jest } from '@jest/globals';
import { fireEvent, renderRouter, screen } from 'expo-router/testing-library';

// The data layer (APP-04) wraps every route and keeps its cache in AsyncStorage.
jest.mock('@react-native-async-storage/async-storage', () =>
  jest.requireActual('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

// Drives the real routes in src/app (APP-03).
describe('navigation and the sign-in gate', () => {
  it('lets a guest browse the map and the five tabs (FR-AUTH-01)', () => {
    renderRouter('./src/app', { initialUrl: '/' });
    expect(screen.getByText('The map of Lagos arrives in MAP-08.')).toBeTruthy();
    for (const tab of ['Map', 'Search', '+', 'Feed', 'Profile']) {
      expect(screen.getAllByText(tab).length).toBeGreaterThan(0);
    }
    fireEvent.press(screen.getByText('Search'));
    expect(screen.getByText('Search arrives in APP-37.')).toBeTruthy();
  });

  it('asks a guest to sign in before posting, then opens the post screen', () => {
    renderRouter('./src/app', { initialUrl: '/' });
    fireEvent.press(screen.getByLabelText('Post about a place'));
    expect(screen.getByText('Sign in to post about a place.')).toBeTruthy();
    expect(screen.queryByText('The posting flow arrives in APP-33.')).toBeNull();

    fireEvent.press(screen.getByText('Continue as test member (development only)'));
    expect(screen.getByText('The posting flow arrives in APP-33.')).toBeTruthy();
  });

  it('guards the post screen when a guest opens it directly (now://post)', () => {
    renderRouter('./src/app', { initialUrl: '/post' });
    expect(screen.queryByText('The posting flow arrives in APP-33.')).toBeNull();
    expect(screen.getByText('Sign in to post about a place.')).toBeTruthy();

    fireEvent.press(screen.getByText('Continue as test member (development only)'));
    expect(screen.getByText('The posting flow arrives in APP-33.')).toBeTruthy();
  });

  it('shows the profile reason when a guest signs up from Profile', () => {
    renderRouter('./src/app', { initialUrl: '/profile' });
    fireEvent.press(screen.getByText('Sign up or log in'));
    expect(screen.getByText('Sign in to set up your profile.')).toBeTruthy();
  });
});
