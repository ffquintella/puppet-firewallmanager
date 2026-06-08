require 'spec_helper'

# ─────────────────────────────────────────────────────────────────
# Detect the Regent (Artichoke) RSpec runner. Regent has no Hiera
# engine — `lookup()` is stubbed to return the default — so the
# Hiera-driven contexts below are skipped under Regent and only run
# under full rspec-puppet (PDK/CI). The manifest's port-generation
# logic is still exercised under Regent via the "inline ports
# parameter" context, which feeds the data through class params.
# ─────────────────────────────────────────────────────────────────
REGENT = (Object.const_defined?(:RegentSpec) rescue false) # rubocop:disable Style/RescueModifier

# ─────────────────────────────────────────────────────────────────
# Shared facts for a RedHat 10 node.
# Defined as a constant (not a `let`) so it resolves consistently
# across nested describe blocks and inside other `let` blocks,
# including under the Regent (Artichoke) RSpec runner.
# ─────────────────────────────────────────────────────────────────
RHEL10_BASE_FACTS = {
  os: {
    'family'  => 'RedHat',
    'name'    => 'RedHat',
    'release' => { 'major' => '10', 'full' => '10.0' },
  },
}.freeze

describe 'firewallmanager' do
  # ─────────────────────────────────────────────────────────────────
  # Existing Debian baseline (keeps the original test working)
  # ─────────────────────────────────────────────────────────────────
  context 'on Debian (iptables path)' do
    test_on = {
      supported_os: [
        { 'operatingsystem' => 'Debian', 'operatingsystemrelease' => ['10'] },
      ],
    }

    on_supported_os(test_on).each do |_os, os_facts|
      let(:facts) { os_facts }

      context 'with defaults (disabled)' do
        it { is_expected.to compile }
        it { is_expected.not_to contain_class('firewallmanager::firewalld') }
      end
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # RedHat 10 — firewalld path, no hiera data
  # ─────────────────────────────────────────────────────────────────
  context 'on RedHat 10 (firewalld path)' do
    let(:facts) { RHEL10_BASE_FACTS }

    context 'with defaults (disabled)' do
      it { is_expected.to compile }
      it { is_expected.not_to contain_class('firewallmanager::firewalld') }
      it { is_expected.not_to contain_class('firewalld') }
    end

    context 'with enabled => true' do
      let(:params) { { enabled: true } }

      it { is_expected.to compile }

      it 'routes to firewalld, not iptables' do
        is_expected.to contain_class('firewallmanager::firewalld')
        is_expected.not_to contain_class('firewallmanager::pre')
        is_expected.not_to contain_class('firewallmanager::post')
      end

      it 'manages the firewalld service' do
        is_expected.to contain_class('firewalld').with(default_zone: 'public')
      end

      it 'creates the public zone with DROP target (block_default=true)' do
        is_expected.to contain_firewalld_zone('public').with(
          ensure: 'present',
          target: 'DROP',
        )
      end

      it 'allows SSH by default' do
        is_expected.to contain_firewalld_service('ssh').with(
          ensure: 'present',
          zone:   'public',
        )
      end

      it 'accepts ICMP (IPv4 and IPv6) by default' do
        is_expected.to contain_firewalld_rich_rule('accept icmp ipv4').with(
          zone:     'public',
          family:   'ipv4',
          protocol: { 'value' => 'icmp' },
          action:   'accept',
        )
        is_expected.to contain_firewalld_rich_rule('accept icmp ipv6').with(
          zone:     'public',
          family:   'ipv6',
          protocol: { 'value' => 'ipv6-icmp' },
          action:   'accept',
        )
      end

      it 'assigns loopback to trusted zone' do
        is_expected.to contain_firewalld_zone('trusted').with(
          interfaces: ['lo'],
        )
      end
    end

    context 'with block_default => false' do
      let(:params) { { enabled: true, block_default: false } }

      it { is_expected.to compile }
      it 'uses default zone target when block_default is false' do
        is_expected.to contain_firewalld_zone('public').with(target: 'default')
      end
    end

    context 'with allow_icmp => false' do
      let(:params) { { enabled: true, allow_icmp: false } }

      it { is_expected.to compile }
      it { is_expected.not_to contain_firewalld_rich_rule('accept icmp ipv4') }
      it { is_expected.not_to contain_firewalld_rich_rule('accept icmp ipv6') }
    end

    context 'with allow_sshd => false' do
      let(:params) { { enabled: true, allow_sshd: false } }

      it { is_expected.to compile }
      it { is_expected.not_to contain_firewalld_service('ssh') }
    end

    context 'with allow_localhost => false' do
      let(:params) { { enabled: true, allow_localhost: false } }

      it { is_expected.to compile }
      it { is_expected.not_to contain_firewalld_zone('trusted') }
    end

    context 'with purge => true' do
      let(:params) { { enabled: true, purge: true } }

      it { is_expected.to compile }
      it 'enables zone purge options' do
        is_expected.to contain_firewalld_zone('public').with(
          purge_rich_rules: true,
          purge_services:   true,
          purge_ports:      true,
        )
      end
    end

    context 'with inline ports parameter' do
      let(:params) do
        {
          enabled: true,
          ports:   {
            '8080' => { 'tcp' => 'allow' },
            '9090' => { 'tcp' => 'allow', 'udp' => 'allow' },
            '23'   => { 'tcp' => 'drop',  'udp' => 'drop' },
          },
        }
      end

      it { is_expected.to compile }

      it 'opens allowed ports' do
        is_expected.to contain_firewalld_port('8080/tcp').with(
          zone:     'public',
          port:     '8080',
          protocol: 'tcp',
        )
        is_expected.to contain_firewalld_port('9090/tcp').with(zone: 'public')
        is_expected.to contain_firewalld_port('9090/udp').with(zone: 'public')
      end

      it 'does not create firewalld_port for dropped ports (DROP zone handles it)' do
        is_expected.not_to contain_firewalld_port('23/tcp')
        is_expected.not_to contain_firewalld_port('23/udp')
      end
    end
  end

  # Hiera-driven scenarios — only run under full rspec-puppet (Regent has no Hiera).
  unless REGENT
  # ─────────────────────────────────────────────────────────────────
  # Scenario 1: monitoring server ports via hiera (frwRule::ports)
  # Ports: 5666/tcp, 50000/tcp, 50002/tcp, 55001/tcp, 55002/tcp
  # ─────────────────────────────────────────────────────────────────
  context 'on RedHat 10 — monitoring server ports from hiera' do
    let(:hiera_config) { 'spec/fixtures/hiera_firewalld.yaml' }
    let(:facts) do
      RHEL10_BASE_FACTS.merge(clientcert: 'monitoring_server')
    end
    let(:params) { { enabled: true } }

    it { is_expected.to compile }

    it 'routes to the firewalld class' do
      is_expected.to contain_class('firewallmanager::firewalld')
    end

    it 'opens NRPE port 5666/tcp' do
      is_expected.to contain_firewalld_port('5666/tcp').with(
        ensure:   'present',
        zone:     'public',
        port:     '5666',
        protocol: 'tcp',
      )
    end

    it 'opens monitoring port 50000/tcp' do
      is_expected.to contain_firewalld_port('50000/tcp').with(
        ensure:   'present',
        zone:     'public',
        port:     '50000',
        protocol: 'tcp',
      )
    end

    it 'opens monitoring port 50002/tcp' do
      is_expected.to contain_firewalld_port('50002/tcp').with(
        ensure:   'present',
        zone:     'public',
        port:     '50002',
        protocol: 'tcp',
      )
    end

    it 'opens monitoring port 55001/tcp' do
      is_expected.to contain_firewalld_port('55001/tcp').with(
        ensure:   'present',
        zone:     'public',
        port:     '55001',
        protocol: 'tcp',
      )
    end

    it 'opens monitoring port 55002/tcp' do
      is_expected.to contain_firewalld_port('55002/tcp').with(
        ensure:   'present',
        zone:     'public',
        port:     '55002',
        protocol: 'tcp',
      )
    end

    it 'applies drop-all zone target (default block_default=true)' do
      is_expected.to contain_firewalld_zone('public').with(target: 'DROP')
    end

    it 'still allows SSH alongside the monitoring ports' do
      is_expected.to contain_firewalld_service('ssh').with(
        ensure: 'present',
        zone:   'public',
      )
    end
  end

  # ─────────────────────────────────────────────────────────────────
  # Scenario 2: FTP server ports via hiera (frwRule::ports)
  # Ports: 20/tcp+udp, 21/tcp+udp, 50000/tcp, 50001/tcp
  # ─────────────────────────────────────────────────────────────────
  context 'on RedHat 10 — FTP server ports from hiera' do
    let(:hiera_config) { 'spec/fixtures/hiera_firewalld.yaml' }
    let(:facts) do
      RHEL10_BASE_FACTS.merge(clientcert: 'ftp_server')
    end
    let(:params) { { enabled: true } }

    it { is_expected.to compile }

    it 'routes to the firewalld class' do
      is_expected.to contain_class('firewallmanager::firewalld')
    end

    it 'opens FTP data port 20/tcp' do
      is_expected.to contain_firewalld_port('20/tcp').with(
        ensure:   'present',
        zone:     'public',
        port:     '20',
        protocol: 'tcp',
      )
    end

    it 'opens FTP data port 20/udp' do
      is_expected.to contain_firewalld_port('20/udp').with(
        ensure:   'present',
        zone:     'public',
        port:     '20',
        protocol: 'udp',
      )
    end

    it 'opens FTP control port 21/tcp' do
      is_expected.to contain_firewalld_port('21/tcp').with(
        ensure:   'present',
        zone:     'public',
        port:     '21',
        protocol: 'tcp',
      )
    end

    it 'opens FTP control port 21/udp' do
      is_expected.to contain_firewalld_port('21/udp').with(
        ensure:   'present',
        zone:     'public',
        port:     '21',
        protocol: 'udp',
      )
    end

    it 'opens passive data port 50000/tcp' do
      is_expected.to contain_firewalld_port('50000/tcp').with(
        ensure:   'present',
        zone:     'public',
        port:     '50000',
        protocol: 'tcp',
      )
    end

    it 'opens passive data port 50001/tcp' do
      is_expected.to contain_firewalld_port('50001/tcp').with(
        ensure:   'present',
        zone:     'public',
        port:     '50001',
        protocol: 'tcp',
      )
    end

    it 'applies drop-all zone target (default block_default=true)' do
      is_expected.to contain_firewalld_zone('public').with(target: 'DROP')
    end

    it 'still allows SSH alongside the FTP ports' do
      is_expected.to contain_firewalld_service('ssh').with(
        ensure: 'present',
        zone:   'public',
      )
    end
  end
  end # unless REGENT — end Hiera-driven scenarios

  # ─────────────────────────────────────────────────────────────────
  # Guard: RHEL 7 still uses iptables, not firewalld
  # ─────────────────────────────────────────────────────────────────
  context 'on RedHat 7 (iptables path — not firewalld)' do
    let(:facts) do
      {
        kernel: 'Linux',
        os:     {
          'family'  => 'RedHat',
          'name'    => 'RedHat',
          'release' => { 'major' => '7', 'full' => '7.9' },
          'selinux' => { 'enabled' => false },
        },
      }
    end

    context 'with enabled => true' do
      let(:params) { { enabled: true } }

      it { is_expected.to compile }
      it { is_expected.not_to contain_class('firewallmanager::firewalld') }
      it { is_expected.to contain_class('firewallmanager::pre') }
      it { is_expected.to contain_class('firewallmanager::post') }
    end
  end
end
