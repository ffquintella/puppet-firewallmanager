# firewallmanager::firewalld
#
# @summary Manages firewall rules via firewalld (used on RedHat 10+ family).
#
# @example
#   include firewallmanager::firewalld
class firewallmanager::firewalld (
  Boolean $allow_icmp      = true,
  Boolean $allow_localhost = true,
  Boolean $allow_sshd      = true,
  Boolean $block_default   = true,
  Boolean $purge           = false,
  Hash    $ports           = {},
  Hash    $rules           = {},
) {
  $zone = 'public'

  class { 'firewalld':
    default_zone => $zone,
  }

  firewalld_zone { $zone:
    ensure           => present,
    target           => $block_default ? { true => 'DROP', default => 'default' },
    purge_rich_rules => $purge,
    purge_services   => $purge,
    purge_ports      => $purge,
  }

  # In firewalld, the loopback interface is handled automatically by the
  # built-in 'lo' zone (firewalld 1.0+). Explicit assignment only needed
  # when allow_localhost is requested and we want to be unambiguous.
  if $allow_localhost {
    firewalld_zone { 'trusted':
      ensure     => present,
      interfaces => ['lo'],
    }
  }

  if $allow_icmp {
    firewalld_rich_rule { 'accept icmp ipv4':
      ensure   => present,
      zone     => $zone,
      family   => 'ipv4',
      protocol => { 'value' => 'icmp' },
      action   => 'accept',
    }
    firewalld_rich_rule { 'accept icmp ipv6':
      ensure   => present,
      zone     => $zone,
      family   => 'ipv6',
      protocol => { 'value' => 'ipv6-icmp' },
      action   => 'accept',
    }
  }

  # firewalld tracks RELATED/ESTABLISHED connections automatically via
  # nf_conntrack — no explicit rule needed here.

  if $allow_sshd {
    firewalld_service { 'ssh':
      ensure => 'present',
      zone   => $zone,
    }
  }

  $ports.each |String $cmd_port, Hash $proto_cmd| {
    $proto_cmd.each |String $protocol, String $command| {
      if $command == 'allow' {
        firewalld_port { "${cmd_port}/${protocol}":
          ensure   => present,
          zone     => $zone,
          port     => $cmd_port,
          protocol => $protocol,
        }
      }
      # 'drop' for a specific port in a DROP-target zone is a no-op:
      # unmatched traffic is already dropped by the zone target.
    }
  }

  $rules.each |String $rule_name, Hash $rule| {
    $src_addr = $rule['source'] ? {
      undef   => undef,
      ''      => undef,
      default => $rule['sourcemask'] ? {
        undef   => $rule['source'],
        ''      => $rule['source'],
        default => "${rule['source']}/${rule['sourcemask']}",
      },
    }
    $dst_addr = $rule['destination'] ? {
      undef   => undef,
      ''      => undef,
      default => $rule['destinationmask'] ? {
        undef   => $rule['destination'],
        ''      => $rule['destination'],
        default => "${rule['destination']}/${rule['destinationmask']}",
      },
    }

    firewalld_rich_rule { $rule_name:
      ensure      => present,
      zone        => $zone,
      family      => 'ipv4',
      source      => $src_addr ? { undef => undef, default => { 'address' => $src_addr } },
      destination => $dst_addr ? { undef => undef, default => { 'address' => $dst_addr } },
      port        => { 'port' => $rule['port'], 'protocol' => $rule['protocol'] },
      action      => $rule['action'],
    }
  }
}
