import test from 'node:test';
import assert from 'node:assert/strict';
import { hasNameVariable, renderNameVariable } from '../worker/src/lib/messageTemplate.ts';

test('renders every name placeholder with optional spacing and case', () => {
  assert.equal(renderNameVariable('Hi {{name}} / {{ NAME }}!', 'Ada'), 'Hi Ada / Ada!');
  assert.equal(hasNameVariable('Hi {{name}}'), true);
  assert.equal(hasNameVariable('Hi {name}'), false);
});

test('missing names fail only when needed', () => {
  assert.throws(() => renderNameVariable('Hi {{name}}', '  '), /recipient name/i);
  assert.throws(() => renderNameVariable('Hi {{name}}'), /recipient name/i);
  assert.equal(renderNameVariable('Hi there', undefined), 'Hi there');
});

test('names are inserted literally and substitution is not recursive', () => {
  assert.equal(renderNameVariable('Hello {{name}}', ' $& {{name}} '), 'Hello $& {{name}}');
  assert.equal(renderNameVariable('Hi {{unknown}} {{name}}', 'Ada'), 'Hi {{unknown}} Ada');
});
