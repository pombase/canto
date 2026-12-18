#!/usr/bin/env perl

# find FYPO terms that end in "low temperature" or "high temperature"
# replace the term then and the temperature as a condition

use strict;
use warnings;
use Carp;
use feature ':5.10';

use File::Basename;

BEGIN {
  my $script_name = basename $0;

  if (-f $script_name && -d "../etc") {
    chdir "..";
  }
};

use lib qw(lib);

use Canto::Config;
use Canto::TrackDB;
use Canto::Meta::Util;


my $app_name = Canto::Config::get_application_name();

$ENV{CANTO_CONFIG_LOCAL_SUFFIX} ||= 'deploy';

my $suffix = $ENV{CANTO_CONFIG_LOCAL_SUFFIX};

if (!Canto::Meta::Util::app_initialised($app_name, $suffix)) {
  die "The application is not yet initialised, try running the canto_start " .
    "script\n";
}

my $config = Canto::Config::get_config();
my $schema = Canto::TrackDB->new(config => $config);

my $track_schema = Canto::TrackDB->new(config => $config);

my %parent_map = (
  'FYPO:0003903' => 'FYPO:0009007',   # loss of viability at low temperature => "decreased vegetative cell population viability"
  'FYPO:0001387' => 'FYPO:0009007',   # loss of viability at high temperature => "decreased vegetative cell population viability"
  'FYPO:0002141' => 'FYPO:0001357',   # normal cell population growth at low temperature
  'FYPO:0000674' => 'FYPO:0001357',   # normal cell population growth at high temperature
  'FYPO:0005369' => 'FYPO:0001575',   # abolished cell population growth at low temperature
  'FYPO:0004481' => 'FYPO:0001575',   # abolished cell population growth at high temperature
  'FYPO:0000080' => 'FYPO:0001355',   # decreased cell population growth at low temperature
  'FYPO:0000082' => 'FYPO:0001355',   # decreased cell population growth at high temperature
  'FYPO:0005260' => 'FYPO:0004557',   # increased cell population growth at low temperature
  'FYPO:0005258' => 'FYPO:0004557',   # increased cell population growth at high temperature
);

my %name_map = (
  'FYPO:0003903' => 'loss of viability at low temperature',
  'FYPO:0001387' => 'loss of viability at high temperature',
  'FYPO:0002141' => 'normal cell population growth at low temperature',
  'FYPO:0000674' => 'normal cell population growth at high temperature',
  'FYPO:0005369' => 'abolished cell population growth at low temperature',
  'FYPO:0004481' => 'abolished cell population growth at high temperature',
  'FYPO:0000080' => 'decreased cell population growth at low temperature',
  'FYPO:0000082' => 'decreased cell population growth at high temperature',
  'FYPO:0005260' => 'increased cell population growth at low temperature',
  'FYPO:0005258' => 'increased cell population growth at high temperature',
  'FYPO:0001355' => 'decreased vegetative cell population growth',
  'FYPO:0001357' => 'normal vegetative cell population growth',
  'FYPO:0001575' => 'abolished vegetative cell population growth',
  'FYPO:0004557' => 'increased vegetative cell population growth',
  'FYPO:0009007' => 'decreased vegetative cell population viability',
);

my %condition_terms = (
  'low temperature' => 'FYECO:0000006',
  'high temperature' => 'FYECO:0000004',
);

my $track_dbh = $track_schema->storage()->dbh();

my $update_count = 0;

my $proc = sub {
  my $curs = shift;
  my $cursdb = shift;
  my $curs_key = $curs->curs_key();

  my $annotation_rs = $cursdb->resultset('Annotation')
    ->search({ data => { -like => '%FYPO:%' }});

 ANNOTATION: while (defined (my $annotation = $annotation_rs->next())) {

    my $data = $annotation->data();

    my $term_id = $data->{term_ontid};

    if (!$term_id) {
      next ANNOTATION;
    }

    if (!exists $parent_map{$term_id}) {
      next ANNOTATION;
    }

    my $parent_id = $parent_map{$term_id};

    if (defined $parent_id) {
      my $parent_name = $name_map{$parent_id};

      my @current_conditions = ();

      if ($data->{conditions}) {
        @current_conditions = @{$data->{conditions}};
      }

      my $name = $name_map{$term_id} // die;

      if (my $name_cond = $name =~ /at ((low|high) temperature)/) {
        my $name_cond_part = $1;
        my $name_cond_id = $condition_terms{$name_cond_part};

        use Data::Dumper;
        $Data::Dumper::Maxdepth = 3;
#        warn 'old data: ', Dumper([$data]);

        if (grep { $_ eq $name_cond_id } @current_conditions) {
          warn qq|$curs_key: "$name" annotation already has condition "$name_cond_part", changed name to "$parent_name"\n|;
        } else {
          warn qq|$curs_key: adding "$name_cond_part" to "$name", changed name to "$parent_name"\n|;

          $data->{conditions} = [@current_conditions, $name_cond_id];
        }

        $data->{term_ontid} = $parent_id;
        $annotation->data($data);

        $update_count++;

#        warn 'new data: ', Dumper([$data]);

#            $annotation->update();

      } else {
        die "no match for $name\n";
      }
    } else {
      warn "no parent for $term_id";
    }
  }
};

my $txn_proc = sub {
  Canto::Track::curs_map($config, $track_schema, $proc);
};

$track_schema->txn_do($txn_proc);

print "updated: $update_count\n";
