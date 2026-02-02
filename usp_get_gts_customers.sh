#! /bin/bash
# Script to create TIPS Switches from current benchmarks

export LANG=en_US

LOGFILE="$TS_LOGDIR/$(basename $0).$(date +'%Y-%m-%d')"
echo "$0: US TIPS $(date)" 1>&2

export SYBASE=/opt/sybase16
export SYBASE_OCS=OCS-16_0
export INST_CFG=/home/dm126569/UK/GTS/Software/cfg/hfty
export TS_MODE=alpha

# check database config file exists
DBCONFIG=${INST_CFG}/${TS_MODE}_db_properties.cfg
if [ ! -f $DBCONFIG ]; then
    echo "$0 : cannot find $DBCONFIG" 1>&2
    exit 1
fi

# source configuration
. $DBCONFIG
echo DBONFIG = '$DBONFIG' 1>&2

if [ -z $CUST_DATABASE_SERVER ]; then
    echo "$0 : unable to obtain sybase server name" 1>&2
    exit 2
fi

if [ -z $CUST_DATABASE_NAME ]; then
    echo "$0 : unable to obtain sybase database name" 1>&2
    exit 2
fi

if [ -z $CUST_DATABASE_USER ]; then
    echo "$0 : unable to obtain sybase user name" 1>&2
    exit 2
fi

if [ -z $CUST_DATABASE_PWD ]; then
    echo "$0 : unable to obtain sybase password" 1>&2
    exit 2
fi

OS_TYPE=$(uname)

if [ -x "$SYBASE/$SYBASE_OCS/bin/isql64" ]
then
    SQL_BIN=$SYBASE/$SYBASE_OCS/bin/isql64
elif [ -x "$SYBASE/$SYBASE_OCS/bin/isql" ]
then
    SQL_BIN=$SYBASE/$SYBASE_OCS/bin/isql
elif [ $OS_TYPE = "Linux" ]
then
    SQL_BIN="$SYBASE/OCS-15_0/bin/isql"
else
    SQL_BIN="$SYBASE/OCS-12_5/bin/isql"
fi

ISQL="$SQL_BIN -S${CUST_DATABASE_SERVER} -D${CUST_DATABASE_NAME} -U${CUST_DATABASE_USER} -P ${CUST_DATABASE_PWD} -w 19999"
echo "ISQL=$ISQL" 1>&2

$ISQL  <<EOF
    DECLARE @return_value int
    EXEC    @return_value = [dbo].[usp_get_gts_customers]
            @id_business = 229,                        -- put the @id_business parameter value instead of '?' (int)
            @bulk_load = 1,                           -- put the @bulk_load parameter value instead of '?' (int)
            @type = NULL,                               -- put the @type parameter value instead of '?' (char(8))
            @dt_modified = NULL,                   -- put the @dt_modified parameter value instead of '?' (datetime)
            @csv_trading_systems = NULL,   -- put the @csv_trading_systems parameter value instead of '?' (varchar(255))
            @change = NULL,                            -- put the @change parameter value instead of '?' (char(1))
            @debug = NULL                                 -- put the @debug parameter value instead of '?' (int)
    SELECT    'Return Value' = @return_value
go
EOF
