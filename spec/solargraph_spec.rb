# frozen_string_literal: true

describe Solargraph do
  describe '.with_clean_env' do
    it 'falls back to Bundler.with_clean_env' do
      allow(Bundler).to receive(:respond_to?).and_call_original
      allow(Bundler).to receive(:respond_to?).with(:with_original_env).and_return(false)
      allow(Bundler).to receive(:with_clean_env).and_yield
      ran = false

      described_class.with_clean_env { ran = true }

      expect(ran).to be(true)
    end
  end

  describe '.must' do
    it 'returns a value that is set' do
      expect(described_class.must('value') { 'unused' }).to eq('value')
    end

    it 'returns false, which is set' do
      expect(described_class.must(false) { 'unused' }).to be(false)
    end

    it 'raises the message from its block on nil' do
      expect { described_class.must(nil) { 'no value' } }.to raise_error(RuntimeError, 'no value')
    end
  end
end
