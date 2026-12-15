import { toUserFileKey, toUserFavouritesFileName } from './userFileKey';

describe('userFileKey', () => {
  it('uses membership identifier from claims login', () => {
    expect(toUserFileKey('i:0#.user-85a0369d@example.org')).toBe('user-e6760767@example.org');
  });

  it('strips domain prefix from legacy login', () => {
    expect(toUserFileKey('FRASER\\jdoe')).toBe('jdoe');
  });

  it('replaces invalid file name characters', () => {
    expect(toUserFileKey('i:0#.f|membership|user:name*test')).toBe('user_name_test');
  });

  it('builds json file name', () => {
    expect(toUserFavouritesFileName('i:0#.user-85a0369d@example.org')).toBe(
      'user-7d835ad3@example.org'
    );
  });
});
